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

import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/ability/ability_points
import genesis_prime/character/ability/amp_reset
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/account_currency
import genesis_prime/character/account_inventory
import genesis_prime/character/achievement_earn
import genesis_prime/character/achievement_stands
import genesis_prime/character/barrier.{type Release, type Wait, Settled, Wait}
import genesis_prime/character/challenge/challenge
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/chat/dev_command
import genesis_prime/character/daily_login
import genesis_prime/character/experience.{
  type Credited, Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/character/flight_purchase
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship
import genesis_prime/character/friendship/own_status
import genesis_prime/character/generic_unlock
import genesis_prime/character/group/finder
import genesis_prime/character/group/group
import genesis_prime/character/guild/founding
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_bank
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/guild/guild_items
import genesis_prime/character/info/info
import genesis_prime/character/instance
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/conversion
import genesis_prime/character/item/currency
import genesis_prime/character/item/equip_requirement
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_placement
import genesis_prime/character/item/rune_edit
import genesis_prime/character/item/rune_install
import genesis_prime/character/item/satchel_move
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/item/wear
import genesis_prime/character/item/wearer
import genesis_prime/character/item_store/item_store
import genesis_prime/character/item_store/store_catalog
import genesis_prime/character/keys/keys
import genesis_prime/character/loot_bag
import genesis_prime/character/loot_holder
import genesis_prime/character/loot_take
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/message as character_message
import genesis_prime/character/path_gain
import genesis_prime/character/path_mission
import genesis_prime/character/path_reward
import genesis_prime/character/path_window
import genesis_prime/character/public_event_pay
import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/objective.{type ScriptRows}
import genesis_prime/character/quest/pushed_item
import genesis_prime/character/quest/quest
import genesis_prime/character/quest/quest_advance
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_start_item
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/tutorial.{type Chain}
import genesis_prime/character/reputation_standing
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/house
import genesis_prime/character/residence/house_door
import genesis_prime/character/residence/neighbour_invite
import genesis_prime/character/residence/neighbours
import genesis_prime/character/residence/plot_exit
import genesis_prime/character/residence/privacy
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_property
import genesis_prime/character/residence/visit
import genesis_prime/character/reward/contract_track.{
  type TrackOwner, TrackOwner,
}
import genesis_prime/character/reward/good_contract
import genesis_prime/character/reward/reward_rotation
import genesis_prime/character/roll/roll
import genesis_prime/character/seat
import genesis_prime/character/support/report
import genesis_prime/character/taxi_unlock
import genesis_prime/character/title_grant
import genesis_prime/character/trade/trade
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/character/tradeskill/craft
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/gather
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/character/tradeskill/talents
import genesis_prime/character/tradeskill/tool_grant
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/tradeskill/tradeskill_trainer
import genesis_prime/character/vendor/vendor.{type Vendors}
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_repair
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/character/vendor/vendor_trade
import genesis_prime/character/who_list
import genesis_prime/character/world_entry
import genesis_prime/data/message/action_set_save.{type ActionSetSave}
import genesis_prime/data/message/action_set_switch_request.{
  type ActionSetSwitchRequest,
}
import genesis_prime/data/message/amp_reset_request.{type AmpResetRequest}
import genesis_prime/data/message/auction_asked.{type AuctionAsked}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/chair_sit_request.{type ChairSitRequest}
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/communicator_message.{CommunicatorMessage}
import genesis_prime/data/message/conversion_asked
import genesis_prime/data/message/disconnect_reason.{
  type DisconnectReason, LostUserServer,
}
import genesis_prime/data/message/emote_request.{type EmoteRequest}
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/flight_purchase_request.{
  type FlightPurchaseRequest,
}
import genesis_prime/data/message/friend_window_asked.{type FriendWindowAsked}
import genesis_prime/data/message/friendship_add_by_identity.{
  FriendshipAddByIdentity,
}
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/generic_unlock_request.{
  type GenericUnlockRequest,
}
import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import genesis_prime/data/message/group_character
import genesis_prime/data/message/group_place
import genesis_prime/data/message/guild_bank_asked
import genesis_prime/data/message/guild_bank_money_request.{
  type GuildBankMoneyRequest,
}
import genesis_prime/data/message/guild_bank_tab_open.{type GuildBankTabOpen}
import genesis_prime/data/message/guild_register
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/housing_decor_asked.{type HousingDecorAsked}
import genesis_prime/data/message/housing_plug_asked.{type HousingPlugAsked}
import genesis_prime/data/message/housing_visit_asked.{type HousingVisitAsked}
import genesis_prime/data/message/instance_asked.{type InstanceAsked}
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/item_salvage_request.{type ItemSalvageRequest}
import genesis_prime/data/message/item_store_asked.{type ItemStoreAsked}
import genesis_prime/data/message/market_asked.{type MarketAsked}
import genesis_prime/data/message/neighbour_invite_request.{
  type NeighbourInviteRequest,
}
import genesis_prime/data/message/path_change_request
import genesis_prime/data/message/path_place_request.{type PathPlaceRequest}
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/quest_turn_in as quest_turn_in_message
import genesis_prime/data/message/random_roll_request.{type RandomRollRequest}
import genesis_prime/data/message/recall_action.{type RecallAction}
import genesis_prime/data/message/repair_asked
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/data/message/resource_convert.{type ResourceConvert}
import genesis_prime/data/message/rune_install_request.{type RuneInstallRequest}
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/message/take_loot.{type TakeLoot}
import genesis_prime/data/message/trade_asked.{type TradeAsked}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/message/vendor_buyback
import genesis_prime/data/message/vendor_purchase as vendor_purchase_message
import genesis_prime/data/message/vendor_repair.{type VendorRepair} as _
import genesis_prime/data/table/creature2
import genesis_prime/data/table/currency_type
import genesis_prime/data/table/id.{
  type Item2Id, type TradeskillId, CurrencyTypeId, Faction2Id, Item2Id, Quest2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/quest2
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/grid_point
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/random
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type LogLevel, type Now, LogDebug, LogError, LogInfo,
  LogWarning,
}
import genesis_prime/platform/store/hobby
import genesis_prime/platform/store/item_gives.{type ItemGives, ItemGives}
import genesis_prime/platform/store/store.{
  type AccountId, type HeldItem, AccountId,
}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/platform/who_index
import genesis_prime/platform/who_table.{type LookedUp}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/chat/who
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/creature/creature_drop.{
  type Drop, type DropList, type DropLists,
}
import genesis_prime/shared/creature/creature_set.{type Sets}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/creature/killed_unit
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/deadline_timer.{type DeadlineTimer}
import genesis_prime/shared/friendship/friend_tell
import genesis_prime/shared/friendship/neighbour_tell
import genesis_prime/shared/group/group_tell
import genesis_prime/shared/guild/guild_tell
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/buyback.{type Buyback}
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/item/loot_bag_content.{type BagContents}
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/item_store/purchase_refusal
import genesis_prime/shared/player/account_currency_frame
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/player/path_log
import genesis_prime/shared/player/place_save
import genesis_prime/shared/player/save_retry
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/prerequisite.{Factions}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/cast_refusal
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/tradeskill/harvest_yield.{type Harvest}
import genesis_prime/shared/tradeskill/talent_bonus
import genesis_prime/shared/unit/copy.{
  BarsChanged, GearChanged, GearKind, GroupChanged, GuildChanged, ItemsChanged,
  LevelChanged, LevelKind, PathChanged, QuestsChanged, TitleChanged,
  TradeskillsChanged,
}
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/pinata_look
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/message as unit_message
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// What the rule reads besides the state: the client's tables and the game numbers, and the
/// loadout the character entered with (the bag slots the abilities of a level go into),
/// none of which a step changes.
pub type Rules {
  Rules(
    tables: table_store.Tables,
    numbers: GameNumbers,
    /// What each creature's death can drop (genesis_prime/shared/creature/creature_drop).
    drops: DropLists,
    /// What each loot bag with a retail record gives (genesis_prime/shared/item/loot_bag_content).
    bag_contents: BagContents,
    /// What the item store sells (genesis_prime/character/item_store/store_catalog).
    store_catalog: store_catalog.Catalog,
    /// What the harvest nodes give and the tools the quests hand out
    /// (genesis_prime/shared/tradeskill/harvest_yield).
    harvest: Harvest,
    loadout: Loadout,
    account_id: AccountId,
    /// The realm's name, the one a whisper's realm name must equal.
    realm_name: String,
    /// The realm's id, which the client's residence records and decor name.
    realm_id: Int,
    /// The connection a whisper's replies are told to.
    connection: ConnectionId,
    /// Whether a `!` line is a development command.
    dev_commands: Bool,
    /// The entitlement counts the server gives every account
    /// (genesis_prime/shared/player/account_entitlement `given`).
    given_entitlements: Dict(Int, Int),
    /// Where a recall lands a player, by BindPoint id: the place beside the Transmat Terminal
    /// of that bind point (genesis_prime/shared/creature/bind_creature `landings`).
    bind_places: Dict(Int, Place),
    /// The path missions whose beacon a spawn of the load is
    /// (genesis_prime/shared/player/path_target `beaconed`).
    beaconed_missions: Set(Int),
    quests: QuestRules,
    /// The time, on the monotonic clock, by which the end in progress gives up its save
    /// (genesis_prime/connection/state `end_with`); none while no end is in progress. What an
    /// end's retry may wait is what is left of it.
    ending_by_ms: Option(Int),
  )
}

/// What the quest rules read of the content load (genesis_prime/connection/state
/// `Settings`): the objectives that count a unit again, the scripted ones a settle leaves open
/// or completes at a marker, the script rows, the tutorial chain, the creatures that sell and the
/// creature-set value of each creature that has one.
pub type QuestRules {
  QuestRules(
    reused_unit_objectives: Set(Int),
    held_objectives: Set(Int),
    arrival_objectives: Set(Int),
    script_rows: ScriptRows,
    tutorial_chain: Chain,
    vendors: Vendors,
    creature_sets: Sets,
  )
}

/// The deadline timers the character moves: each is one timer of the connection, moved by the
/// earliest moment its things run out.
pub type Deadline {
  /// The quests' deadlines.
  OfQuests
  /// The held items' expiry.
  OfItems
  /// The started challenge's time limit.
  OfChallenge
  /// The loot holder's corpses.
  OfLoot
  /// The next moment the mail changes by itself.
  OfMail
  /// The next moment one of the player's commodity orders runs out.
  OfMarket
  /// The next moment an item auction the player sells or leads runs out.
  OfAuction
  /// The read of the visited home, gathering its owner's changes (`visit`).
  OfVisit
  /// The wait of the held invite to be neighbours (`neighbour_invite.timeout_ms`).
  OfNeighbourInvite
}

/// What one step decided, in order, for the host to carry out.
pub type Out {
  /// A message for the link.
  ToLink(message: link_message.Message)
  /// A message for the unit.
  ToUnit(message: unit_message.CharacterMessage)
  /// A log line; the host says whom it is about.
  Log(level: LogLevel, text: String)
  /// The host draws `count` values of the connection's random stream and answers `Drawn`: the
  /// turn-in's rewards need them.
  Draw(count: Int)
  /// The character's ask: the host waits for its answer and the character's next message is
  /// `Answered`. It ends the step: nothing follows it.
  Ask(request: store.Request, kind: character_ask.Kind)
  /// The save ended, with an answer or without one, and what follows it goes on
  /// (genesis_prime/character/character_ask `AfterSave`): the host carries on with the player, the
  /// leave or the camp. It ends the step.
  SaveDone(then: after_save.AfterSave)
  /// The connection ends with reason 8 and this error line, and the ask's pending work is
  /// discarded: nothing more is saved. It ends the step.
  Ends(level: LogLevel, text: String)
  /// The server began stopping, so the connection stops waiting. It ends the step.
  StopsWaiting
  /// The server began stopping while the periodic save was out: the player goes on in the world
  /// and takes no more of this step, and the stop that follows saves. It ends the step.
  WaitsForTheStop
  /// The character's ask of the player's map (`Summon`, `Leave`): the host sends it to the map
  /// and incarnation of the unit and waits for the answer, which is the next message
  /// (`Answered`). It ends the step.
  AskMap(message: map_message.Message, kind: character_ask.Kind)
  /// The character's ask of the map `map`, whichever its run, which Maps never starts for it
  /// (`InUse`, `ResetCopy`). It ends the step.
  AskCopy(map: MapId, message: map_message.Message, kind: character_ask.Kind)
  /// The character's `Ready` for an attempt of its open trade: the host asks the trades service,
  /// with the moment it stops waiting, and the answer is the next message (`Answered`). It ends
  /// the step.
  AsksReady(
    connection: step.ConnectionId,
    invite: trades_rule.InviteRef,
    attempt: Int,
    trader: trades_rule.Trader,
  )
  /// The character's money move with its guild's bank: the host asks the guilds service, with
  /// the moment it stops waiting, and the answer is the next message (`Answered`). It ends the
  /// step.
  AsksGuildBank(
    connection: step.ConnectionId,
    guild: store.GuildId,
    amount: Int,
    held: Int,
    cap: Int,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
  )
  /// An item move with the guild bank, asked of the guilds service with the player held.
  AsksGuildItem(
    connection: ConnectionId,
    guild: store.GuildId,
    move: store.BankItemMove,
    limits: store.BankItemLimits,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
  )
  /// `Ask` with no more time than to the monotonic time `by_ms`. It ends the step.
  AskBy(request: store.Request, kind: character_ask.Kind, by_ms: Int)
  /// The old unit has ended after a map change's leave: the host asks the map of `place`'s
  /// world to take the player there (`world_entry.rejoining`: the unit's own movement is the
  /// connection's) and waits for the answer in `Joining`. It ends the step.
  Joins(place: Place, health: Option(Int), told: Option(String))
  /// The character's timers (the save, the quest reset, the quest deadline, the item
  /// expiry, the loot holder and the challenge) are cancelled: the stay is ending (they are the character's, so the unit's `Leave`
  /// does not end them).
  CancelsStayTimers
  /// Start the timer that saves the player's place.
  StartsSaveTimer
  /// Start the timer that fires in `after_ms` milliseconds, when the place save that got no
  /// answer is asked again (`SaveRetry`). Always after a `CancelsSaveRetry`, since a timer id
  /// that is already running ends the connection.
  StartsSaveRetry(after_ms: Int)
  /// Cancel the save retry timer.
  CancelsSaveRetry
  /// Start the timer that fires at the next quest reset, in `after_ms`.
  StartsQuestResetTimer(after_ms: Int)
  /// The daily login timer starts, to fire in `after_ms` milliseconds: the next UTC midnight.
  StartsDailyLoginTimer(after_ms: Int)
  /// Start or cancel the deadline timer of `timer`: the quests' deadline, the earliest moment a
  /// held item runs out, or the earliest moment a drop's corpse runs out.
  MovesDeadline(timer: Deadline, move: DeadlineTimer)
  /// A tell, watch, group join or log of the chat that the host carries out as it does for the
  /// entry's and the camp's. Never a `Send` (a frame goes to the link), a `TellSay` (it goes to
  /// the unit as `Say`) or a `RunCommand` (it is `RunCommand` here).
  Chatted(effect: chat.Effect)
  /// The host asks the directory whether the character of `row`, which the client's 0x597 `asked`
  /// is about, is online (`AskPresence`: the who row as this character is shown it, then the
  /// registry's group of the row's folded name) and takes the answer as `Presence`: the 0x0599 is
  /// written then. It ends the step.
  Online(row: store.CharacterInfo, asked: CharacterInfoRequest)
  /// The host asks the directory whether the player `name` is online, by the registry's group
  /// alone, since a hidden player still gets invites, and takes the answer as `InvitedPresence`
  /// with `target`. It ends the step.
  LooksUpInvited(name: String, target: Int)
  /// Start the timer of the next round of the account friends' status, to fire in `after_ms`.
  StartsAccountRound(after_ms: Int)
  /// The host reads the who table's rows of `named` in its own process (`AskFriends`)
  /// and takes the answer as `FriendsRead` with `reading`. It ends the step.
  ReadFriends(named: who_table.Named, reading: friend_status.Reading)
  /// Start the timer of the next round of the friends' and neighbours' status, to fire in
  /// `after_ms`.
  StartsFriendRound(after_ms: Int)
  /// A watch, unwatch, tell or timer of the friend invites that the host carries out as it does
  /// for the chat's.
  Invited(effect: friend_invite.ShellEffect)
  /// A watch, tell or retry timer of the group feature that the host carries out.
  Grouped(effect: group.ShellEffect)
  /// A change of the group of a home's visitors, or a tell to it, that the host carries out.
  Visitors(effect: visit.VisitorsEffect)
  /// A watch, unwatch, tell, channel change or retry timer of the guild feature that the host
  /// carries out.
  Guilded(effect: guild.ShellEffect)
  /// A watch, unwatch, tell, group change or retry timer of the custom channels feature that
  /// the host carries out.
  Channelled(effect: custom_channels.ShellEffect)
  /// What the trade feature has the connection carry out.
  Traded(effect: trade.ShellEffect)
  /// A tell, table read or resend timer of the who list that the host carries out.
  Listed(effect: who_list.ShellEffect)
  /// A development command line the tables allow, to be run by the host after what came
  /// before it; always the last out of its step.
  RunCommand(command: dev_command.Command)
  /// A `!go` to `destination`, with the facts the unit read when it answered the probe the
  /// command made and the residence the character holds: the host runs the command's checks
  /// against them. Always the last out of its step.
  Goes(
    destination: dev_command.Destination,
    facts: unit_facts.Facts,
    residence: Option(store.HeldResidence),
  )
  /// Start the deadline of the pull numbered `request`: when it passes the host sends
  /// `ReportLate(request)`.
  StartsReportDeadline(request: Int)
  /// The pull numbered `request` was answered or superseded: its deadline is cancelled.
  CancelsReportDeadline(request: Int)
  /// The unit failed (`UnitFailed`): the connection ends as `end_for` does when `notice` is none
  /// and, with a notice, tells the client it first. The place and health saved are the unit's
  /// last report. It ends the step. A failure while an end's pull is out gives no `Fails`: that
  /// end has begun, so the report answers its pull.
  Fails(text: String, notice: Option(DisconnectReason))
  /// The connection ends with this error line and nothing written to the client: a message its
  /// own code never sends, or the server's own state broken. The player's place is saved as in
  /// the world. It ends the step.
  Breaks(text: String)
}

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
      dropped(state:, what: "a message of the leaving unit")
    Some(_), _ | None, _ -> taken(state:, rules:, now:, message:)
  }
  let after = items_gained(before: state.items, state: after, rules:)
  let after = progress_gained(before: state, state: after, rules:)
  let after = hobbies_unlocked(before: state.loaded.level, state: after)
  let #(after, copied) =
    tiers_copied(before: state.tradeskills, state: after, rules:)
  let after = ignored_changed(before: state, state: after)
  // A step tells whatever it changed of the row the who list shows, ahead of its outs, since
  // an ask or a join ends them.
  let #(after, told) =
    who_decided(
      state: after,
      decided: who_list.changed(
        state: after.who,
        row: listed_row(state: after, rules:),
      ),
    )
  let #(after, reopened) = entry_rights_changed(before: state, state: after)
  // A changed friend or neighbour list drops what was held of a character that left it and
  // starts the rounds of a first one.
  let #(after, befriended) = friends_changed(before: state, state: after)
  // The guilds service is told a changed level or path, ahead of the step's outs for the same
  // reason.
  let #(after, levelled) =
    guild_decided(
      state: after,
      decided: guild.changed(
        state: after.guild,
        player: guild_player(state: after, rules:),
      ),
    )
  // An offered stack or the purse the step changed is taken back from the open trade, and the
  // unit is told which stacks its uses may not take.
  // What the character holds is read for it only while a trade is open: every step passes here.
  let #(after, lapsed) = case trade.is_open(trade: after.trade) {
    True ->
      trade_decided(
        state: after,
        decided: trade.changed(
          trade: after.trade,
          holdings: trade_holdings(state: after, rules:),
        ),
      )
    False -> #(after, [])
  }
  let #(after, locked) = case
    trade.offered_unsent(trade: after.trade, items: after.items)
  {
    True -> {
      let #(after, locked, _) =
        items_copied(state: after, items: after.items, before: [])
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
      calls_after_quest_state(state: after, rules:, outs:),
    ]),
  )
}

/// The state that owes the hobbies a step's level-up unlocked (`hobby.lacked`): the end of the
/// input asks the store for them (`hobbies_reconciled`), as an ask is not the unit's event's to
/// make. Those the character lacked before the rise are the load's to give.
fn hobbies_unlocked(before before: Int, state state: State) -> State {
  use <- bool.guard(when: state.loaded.level == before, return: state)
  let held = state.tradeskills
  let lacked_before = hobby.lacked(held:, level: before)
  let unlocked =
    hobby.lacked(held:, level: state.loaded.level)
    |> list.filter(fn(entry) { !list.contains(lacked_before, entry) })
  State(..state, hobbies_owed: list.append(state.hobbies_owed, unlocked))
}

/// The unit's copy of the tradeskill tiers after a step that changed them: a tradeskill learned
/// or dropped, or experience that reached a tier.
fn tiers_copied(
  before before: List(store.HeldTradeskill),
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  use <- bool.guard(when: state.tradeskills == before, return: #(state, []))
  let tiers =
    tradeskill_book.tiers(book: state.tradeskills, tables: rules.tables)
  use <- bool.guard(
    when: tradeskill_book.tiers(book: before, tables: rules.tables) == tiers,
    return: #(state, []),
  )
  let #(state, out, _) =
    copy_sent(state:, change: TradeskillsChanged(tiers:), before: [])
  #(state, [out])
}

/// A step that changed who may enter the player's home (its level, its neighbour list or whom
/// it ignores) tells those who visit that home. The same change may end a link by which the
/// player itself visits another, so it reads that visit again too. The store holds the change by
/// then.
fn entry_rights_changed(
  before before: State,
  state state: State,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: state.privacy == before.privacy
      && state.neighbouring.neighbours == before.neighbouring.neighbours
      && {
      state.friendships == before.friendships || state.ignored == before.ignored
    },
    return: #(state, []),
  )
  let told = case state.residence {
    Some(held) -> [
      Visitors(effect: visit.TellsVisitors(residence_id: held.residence_id)),
    ]
    None -> []
  }
  let #(state, reads) = visit_changed(state:, change: nothing_placed)
  #(state, list.append(told, reads))
}

/// A change of the visited home that moves no decor: only who may enter it.
const nothing_placed =
  map_answer.PlotChange(placed: [], gone: [], house: map_answer.SameHouse)

/// The visited home changed (`visit.changed`): the timer that reads it again starts, unless one
/// runs, or the player is on its way out, where the claim made again starts it.
fn visit_changed(
  state state: State,
  change change: map_answer.PlotChange,
) -> #(State, List(Out)) {
  let #(visiting, start) = visit.changed(visit: state.visiting, change:)
  let state = State(..state, visiting:)
  case start, between_maps(state) || stay_held(state:) {
    Some(after_ms), False -> #(state, [
      MovesDeadline(
        timer: OfVisit,
        move: deadline_timer.StartDeadlineTimer(after_ms:),
      ),
    ])
    Some(_), True | None, _ -> #(state, [])
  }
}

/// `effect` for the group of those who visit the home `visiting` is of, none when it is of none.
fn visitors_group(
  visiting visiting: visit.Visit,
  effect effect: fn(Int) -> visit.VisitorsEffect,
) -> List(Out) {
  case visit.stood_on(visit: visiting, own: None) {
    Some(held) -> [Visitors(effect: effect(held.residence_id))]
    None -> []
  }
}

/// The ignored characters after a step that changed the held list, ahead of the who row that
/// hides from them.
fn ignored_changed(before before: State, state state: State) -> State {
  use <- bool.guard(
    when: state.friendships == before.friendships,
    return: state,
  )
  State(..state, ignored: friendship.ignored(held: state.friendships))
}

/// The friends' state after a step that changed the friend list or the neighbour list.
fn friends_changed(
  before before: State,
  state state: State,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: state.friendships == before.friendships
      && state.neighbouring.neighbours == before.neighbouring.neighbours,
    return: #(state, []),
  )
  friends_decided(
    state:,
    decided: friend_status.held_changed(
      state: state.friends,
      own: store.character_id_number(id: state.character_id),
      held: state.friendships,
      neighbours: state.neighbouring.neighbours,
    ),
  )
}

/// The friends' state after a step of it, and what the step decided, as the host carries it
/// out.
fn friends_decided(
  state state: State,
  decided decided: #(friend_status.State, List(friend_status.Effect)),
) -> #(State, List(Out)) {
  let #(friends, effects) = decided
  let #(logs, frames, carried) =
    sorted(effects:, by: fn(effect) {
      case effect {
        friend_status.Send(frame:) -> AsFrame(frame:)
        friend_status.Start(after_ms:) ->
          AsCarried(StartsFriendRound(after_ms:))
        friend_status.Read(character_ids:, reading:) ->
          AsCarried(ReadFriends(
            named: who_table.Characters(ids: character_ids),
            reading:,
          ))
      }
    })
  let #(state, written) = writing(state: State(..state, friends:), frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// The account friends' status after a step of it, and what the step decided, as the host
/// carries it out.
fn account_status_decided(
  state state: State,
  decided decided: #(account_status.State, List(account_status.Effect)),
) -> #(State, List(Out)) {
  let #(held, effects) = decided
  account_status_carried(state: State(..state, account_status: held), effects:)
}

fn account_status_carried(
  state state: State,
  effects effects: List(account_status.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, carried) =
    sorted(effects:, by: fn(effect) {
      case effect {
        account_status.Send(frame:) -> AsFrame(frame:)
        account_status.Start(after_ms:) ->
          AsCarried(StartsAccountRound(after_ms:))
        account_status.Read(account_ids:) ->
          AsCarried(ReadFriends(
            named: who_table.Accounts(ids: account_ids),
            reading: friend_status.ForAccountRound,
          ))
      }
    })
  let #(state, written) = writing(state:, frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// The character is in the world, or its stay goes on after a pause: the rounds of its friends',
/// neighbours' and account friends' status start.
fn friends_entered(state state: State) -> #(State, List(Out)) {
  let #(state, friends) =
    friends_decided(
      state:,
      decided: friend_status.entered(
        state: state.friends,
        own: store.character_id_number(id: state.character_id),
        held: state.friendships,
        neighbours: state.neighbouring.neighbours,
      ),
    )
  let #(state, accounts) =
    account_status_decided(
      state:,
      decided: account_status.entered(state: state.account_status),
    )
  #(state, list.append(friends, accounts))
}

/// What the who list shows of the player now.
fn who_row(state state: State, rules rules: Rules) -> who.WhoPlayer {
  let AccountId(account_id) = rules.account_id
  who.WhoPlayer(
    character_id: store.character_id_number(id: state.character_id),
    name: state.loaded.name,
    realm_name: rules.realm_name,
    guild_name: option.map(guild.nameplate(state.guild), fn(shown) {
      shown.name
    }),
    level: state.loaded.level,
    race_id: state.loaded.race_id.value,
    class_id: state.loaded.class_id.value,
    sex: state.loaded.gender,
    faction_id: state.loaded.faction_id,
    path: state.loaded.path,
    world_zone_id: chat.world_zone_id(state.chat),
    account_id:,
    nickname: option.unwrap(state.status.stored.social.display_name, ""),
    public_note: state.status.stored.social.public_note,
    presence: state.status.presence,
  )
}

/// The row the who index is told of the player: what the list shows, and whom it is kept from.
fn listed_row(
  state state: State,
  rules rules: Rules,
) -> who_index.WhoRow(who.WhoPlayer) {
  let player = who_row(state:, rules:)
  who_index.WhoRow(
    character_id: player.character_id,
    connection: rules.connection,
    player:,
    hides: hides(state:),
    account_id: player.account_id,
  )
}

/// The line of a whisper as this client can show it: the account whisper channel names an
/// account friend, so one from a character the client was not told as one reads as an ordinary
/// whisper.
fn shown_to_the_client(
  state state: State,
  speaker speaker: chat_tell.Speaker,
  line line: chat_tell.Line,
) -> chat_tell.Line {
  let unknown =
    line.channel_type == chat_channel.AccountWhisper
    && !account_status.shows_character(
      state: state.account_status,
      character_id: speaker.character_id,
    )
  case unknown {
    True -> chat_tell.Line(..line, channel_type: chat_channel.Whisper)
    False -> line
  }
}

/// The chat's answer to what the client asked of it: an account whisper to a character the
/// client was told for an account friend is one to that character.
fn chat_taken(
  state state: State,
  rules rules: Rules,
  asked asked: chat.Asked,
) -> #(chat.Chat, List(chat.Effect)) {
  let as_asked = fn() {
    chat.take(
      chat: state.chat,
      asked:,
      realm_name: rules.realm_name,
      connection: rules.connection,
      tables: rules.tables,
      dev_commands: rules.dev_commands,
      items: state.items,
    )
  }
  case asked {
    chat.WhisperAsked(whisper:) if whisper.account == 1 ->
      case
        account_status.shows_name(
          state: state.account_status,
          name: whisper.target_name,
        )
      {
        True ->
          chat.take_account_friend_whisper(
            chat: state.chat,
            whisper:,
            realm_name: rules.realm_name,
            connection: rules.connection,
            tables: rules.tables,
            items: state.items,
          )
        False -> as_asked()
      }
    chat.WhisperAsked(..) | chat.LineAsked(..) -> as_asked()
  }
}

/// Whom the player hides from.
fn hides(state state: State) -> who_index.Hides {
  who_index.Hides(
    invisible: state.status.presence == friendship_presence.Invisible,
    ignored: state.ignored,
  )
}

/// The who list's state after a step of it, and what the step decided, as the host carries it
/// out.
fn who_decided(
  state state: State,
  decided decided: #(who_list.State, List(who_list.Effect)),
) -> #(State, List(Out)) {
  let #(who, effects) = decided
  let #(logs, frames, carried) =
    sorted(effects:, by: fn(effect) {
      case effect {
        who_list.Log(level:, text:) -> AsLine(level:, text:)
        who_list.Send(frame:) -> AsFrame(frame:)
        who_list.Shell(effect:) -> AsCarried(Listed(effect:))
      }
    })
  let #(state, written) = writing(state: State(..state, who:), frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// The items a step added to the held ones, owed to the achievements whose type 9 slots list them:
/// each Item2 whose held stacks add up to more than before the step, in ascending Item2 id,
/// however the stack came (a loot pick, a purchase, a dev grant or a buy back). A move between
/// bags, a sale and a spend add nothing, and the items held at world entry were not gained here.
/// That a gain ticks a type 9 slot is a guess of this server: the client holds no rule for what
/// raises a checklist's progress.
fn items_gained(
  before before: List(HeldItem),
  state state: State,
  rules rules: Rules,
) -> State {
  use <- bool.guard(when: state.items == before, return: state)
  let held_before = stack_totals(items: before)
  let grown =
    stack_totals(items: state.items)
    |> dict.to_list
    |> list.filter(fn(entry) {
      entry.1 > result.unwrap(dict.get(held_before, entry.0), 0)
    })
    |> list.map(fn(entry) { entry.0 })
    |> list.sort(int.compare)
  achievements_owed_by(
    state:,
    rules:,
    subjects: list.map(grown, achievement_earn.ItemGained),
  )
}

/// What the step added to the state that only the state shows, owed to the achievements
/// (`achievement_stands.gained`).
fn progress_gained(
  before before: State,
  state state: State,
  rules rules: Rules,
) -> State {
  achievements_owed_by(
    state:,
    rules:,
    subjects: achievement_stands.gained(
      before:,
      after: state,
      tables: rules.tables,
    ),
  )
}

/// The stacks of each Item2 added up.
fn stack_totals(items items: List(HeldItem)) -> Dict(Int, Int) {
  list.fold(items, dict.new(), fn(totals, item) {
    dict.upsert(totals, item.item2_id.value, fn(total) {
      option.unwrap(total, 0) + item.stack_count
    })
  })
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
        False -> dropped(state:, what: "an event")
        True -> event_taken(state:, rules:, now:, facts:, event:)
      }
    character_message.Expiring(facts:) -> expiring(state:, rules:, now:, facts:)
    character_message.VisitReading(facts:) -> visit_due(state:, facts:)
    character_message.ItemsGiven(facts:, item2_id:, count:, logged_as:) ->
      given(state:, rules:, now:, facts:, item2_id:, count:, logged_as:)
    character_message.CurrencySet(currency_type_id:, amount:) ->
      currency_chosen(state:, rules:, currency_type_id:, amount:)
    character_message.AccountCurrencySet(account_currency_type_id:, total:) ->
      account_currency_chosen(state:, rules:, account_currency_type_id:, total:)
    character_message.AccountItemGiven(account_item_id:) ->
      asks_store(
        state:,
        request: store.AccountItems(store.AddAccountItem(
          account_id: rules.account_id,
          account_item_id:,
        )),
        kind: character_ask.GivingAccountItem,
      )
    character_message.Settle -> settle_chosen(state:, rules:)
    character_message.PathExperienceAdd(amount:) ->
      path_gain_chosen(state:, rules:, amount:)
    character_message.TitleGranted(title_id:) ->
      title_chosen(state:, rules:, now:, title_id:)
    character_message.TitleRevoked(title_id:) ->
      title_revoked(state:, rules:, title_id:)
    character_message.TitleShowRequested(title_id:) ->
      title_show_requested(state:, rules:, now:, title_id:)
    character_message.Spend(from:, ref:, item_guid:, facts:, gives:) ->
      case from == state.unit {
        False -> dropped(state:, what: "a spend")
        True -> spend_taken(state:, rules:, ref:, item_guid:, facts:, gives:)
      }
    character_message.Learn(from:, tradeskill_schematic2_id:) ->
      case from == state.unit {
        False -> dropped(state:, what: "a learn")
        True ->
          learn_taken(
            state:,
            rules:,
            tradeskill_schematic2_ids: [tradeskill_schematic2_id],
            asking: character_ask.Learning,
          )
      }
    character_message.Bind(from:, bind_point_id:) ->
      case from == state.unit {
        False -> dropped(state:, what: "a bind")
        True -> bind_taken(state:, rules:, bind_point_id:)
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
        False -> dropped(state:, what: "a recall")
        True ->
          recall_taken(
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
        False -> dropped(state:, what: "an ask to leave a plot")
        True -> leave_plot_taken(state:, rules:, health:, alive:, map:)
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
        False -> dropped(state:, what: "a rapid transport")
        True ->
          rapid_transport_taken(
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
        False -> dropped(state:, what: "a craft")
        True ->
          craft_taken(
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
        False -> dropped(state:, what: "a grid finish cast")
        True -> grid_finish_told(state:, rules:, now:, cast:, facts:)
      }
    character_message.Credited(credited:) ->
      gained(state:, rules:, now:, credited:, told: None)
    character_message.MatchMoved(copy:, facts:) ->
      match_moved(state:, rules:, facts:, copy:)
    character_message.HeldChanged(facts:) ->
      held_changed(state:, rules:, now:, facts:)
    character_message.QuestDone(facts:, quest_id:) ->
      quest_done(state:, rules:, now:, facts:, quest_id:)
    character_message.Timer(timer:) -> timer_fired(state:, rules:, now:, timer:)
    character_message.DailyLoginEntered ->
      daily_login_entered(state:, rules:, now:)
    character_message.DailyLoginRequested ->
      daily_login_requested(state:, rules:, now:)
    character_message.RewardTrackClaimRequested(reward_id:, choice_index:) ->
      reward_track_claim_requested(
        state:,
        rules:,
        now:,
        reward_id:,
        choice_index:,
      )
    character_message.ItemSalvageRequested(request:) ->
      loot_bag_requested(state:, rules:, now:, request:)
    character_message.GenericUnlockRequested(request:) ->
      generic_unlock_requested(state:, rules:, request:)
    character_message.ChallengeChosen(challenge_id:, choice:) ->
      challenge_chosen(state:, rules:, now:, challenge_id:, choice:)
    character_message.Completing(facts:) ->
      completing(state:, rules:, now:, facts:)
    character_message.Drawn(entropy:) -> drawn(state:, rules:, now:, entropy:)
    character_message.Answered(outcome:) ->
      answered(state:, rules:, now:, outcome:)
    character_message.Save(then:) -> pull(state:, rules:, now:, then:)
    character_message.SaveRetry -> retry_due(state:, rules:, now:)
    character_message.Reported(from:, request:, report:) ->
      reported(state:, rules:, now:, from:, request:, report:)
    character_message.MemberReport(from:, values:) ->
      case from == state.unit {
        False -> dropped(state:, what: "a member report")
        True ->
          group_decided(
            state:,
            decided: group.reported(
              group: state.group,
              connection: rules.connection,
              values:,
            ),
          )
      }
    character_message.ReportLate(request:) ->
      report_late(state:, rules:, now:, request:)
    character_message.Camped(from:, report:) ->
      final(
        state:,
        rules:,
        now:,
        from:,
        report: Some(report),
        then: after_save.Camped,
        warning: None,
      )
    character_message.MapEnded(from:, report:) ->
      case unit_end_wanted(state:, from:) {
        False -> dropped(state:, what: "an end")
        True ->
          last_report_taken(
            state: State(..state, unit_ended: True),
            report: Some(report),
            then: fn(state) {
              final(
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
      case unit_end_wanted(state:, from:) {
        False -> dropped(state:, what: "a map's loss")
        True -> {
          let pulling = state.pulling
          last_report_taken(
            state: State(..state, unit_ended: True),
            report: Some(report),
            then: fn(state) {
              map_lost(state:, rules:, now:, from:, report:, pulling:)
            },
          )
        }
      }
    character_message.UnitEnded(from:, report:, ..) ->
      case unit_end_wanted(state:, from:) {
        False -> dropped(state:, what: "an end")
        True ->
          last_report_taken(
            state: State(..state, unit_ended: True),
            report:,
            then: fn(state) {
              case state.leaving, character.camp_held(state.retry) {
                Some(leaving), _ if leaving.unit == from ->
                  leave_progressed(
                    state:,
                    rules:,
                    leaving: character.Leaving(..leaving, ended: True),
                  )
                // The camp goes on: its save is held, and the leave that follows it finds the
                // unit ended.
                Some(_), True | None, True -> #(state, [])
                Some(_), False | None, False ->
                  final(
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
        False -> dropped(state:, what: "an Applied")
        True -> {
          let #(barrier, release) =
            barrier.applied(barrier: state.barrier, kind:, revision:)
          released_with_chat(state: State(..state, barrier:), release:)
        }
      }
    character_message.Chatted(asked:) -> {
      let #(chat, effects) = chat_taken(state:, rules:, asked:)
      case effects {
        // The group is read now, not after a level's wait (`barrier.own_decision`), so a line
        // never goes to a group joined after it was typed.
        [chat.SaysToParty(line:)] ->
          group_decided(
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
          chat_decided(state:, chat:, effects:)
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
          chat_decided(state: State(..state, channels:), chat:, effects:)
        }
        _ -> chat_decided(state:, chat:, effects:)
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
      chat_decided(state:, chat:, effects:)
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
      chat_decided(state:, chat:, effects:)
    }
    // A whisper to a player who hides from its sender is not heard, so the sender reads what it
    // reads of a player who is not there (`opcode.0x1d9.text`, a marked guess); one's own
    // whisper is heard. A target that hears it answers it by itself while away or busy.
    character_message.Told(tell: chat_tell.Whisper(speaker:, ..) as tell) -> {
      use <- bool.guard(
        when: who_index.hidden_from(
          asker: speaker.character_id,
          character_id: store.character_id_number(id: state.character_id),
          hides: hides(state:),
        ),
        return: #(state, without_player(tell:)),
      )
      let #(chat, effects) =
        chat.told_answering(
          chat: state.chat,
          tell: chat_tell.Whisper(
            ..tell,
            line: shown_to_the_client(state:, speaker:, line: tell.line),
          ),
          reply: own_status.reply(state: state.status),
        )
      chat_decided(state:, chat:, effects:)
    }
    character_message.Told(tell: chat_tell.MailWaiting) ->
      mail_waiting(state:, rules:)
    character_message.Told(tell: chat_tell.OrderFilled(order:, filled:)) -> {
      let #(market, effects) =
        commodity.told(state: state.market, order:, filled:)
      market_told(
        state: State(..state, market:),
        timer: OfMarket,
        seq: None,
        effects:,
      )
    }
    character_message.Told(tell: chat_tell.Auctioned(push:, auction: sent)) -> {
      let #(auction, effects) =
        auction.told(state: state.auction, push:, auction: sent)
      market_told(
        state: State(..state, auction:),
        timer: OfAuction,
        seq: None,
        effects:,
      )
    }
    character_message.Told(tell:) -> {
      let #(chat, effects) = chat.told(chat: state.chat, tell:)
      chat_decided(state:, chat:, effects:)
    }
    character_message.FriendTold(tell:) -> friend_told(state:, rules:, tell:)
    character_message.GroupEntered(own_realm:, map:) ->
      group_decided(
        state:,
        decided: group.entered(
          group: state.group,
          connection: rules.connection,
          card: group_player(state:, rules:, own_realm:).card,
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
      entrance_asked(
        state:,
        rules:,
        from:,
        visit:,
        world_id:,
        return_location_id:,
      )
    character_message.ResetAsked(from:, visit:, world_id:) ->
      reset_asked(state:, from:, visit:, world_id:)
    character_message.GroupAsked(asked:, own_realm:) ->
      group_decided(
        state:,
        decided: group.asked(
          group: state.group,
          player: group_player(state:, rules:, own_realm:),
          asked:,
        ),
      )
    character_message.GroupTold(tell:, own_realm:) ->
      group_decided(
        state:,
        decided: group.told(
          group: state.group,
          player: group_player(state:, rules:, own_realm:),
          tell:,
        ),
      )
    character_message.GroupDelivered(addressed:) ->
      group_decided(
        state:,
        decided: group.delivered(
          group: state.group,
          connection: rules.connection,
          card: fn(own_realm) { group_player(state:, rules:, own_realm:).card },
          addressed:,
          may_play: finder.may_play(rules.tables, state.loaded.level, _),
          world_of: finder.world_of(rules.tables, _),
        ),
      )
    character_message.ChannelsEntered ->
      channels_decided(
        state:,
        decided: custom_channels.entered(
          state: state.channels,
          player: channel_player(state:, rules:),
        ),
      )
    character_message.ChannelAsked(request:) ->
      case state.leaving {
        Some(_) ->
          dropped(state:, what: "a channel request of a leaving player")
        None ->
          channels_decided(
            state:,
            decided: custom_channels.asked(
              state: state.channels,
              player: channel_player(state:, rules:),
              request:,
              now_ms: now.monotonic_ms,
            ),
          )
      }
    character_message.ChannelDelivered(addressed:) ->
      channels_decided(
        state:,
        decided: custom_channels.delivered(
          state: state.channels,
          player: channel_player(state:, rules:),
          addressed:,
        ),
      )
    character_message.GuildEntered(own_realm:) ->
      guild_decided(
        state:,
        decided: guild.entered(
          state: state.guild,
          player: guild_player(state:, rules:),
          realm_id: own_realm,
        ),
      )
    character_message.GuildAsked(request:, own_realm:) ->
      guild_asked(state:, asked: fn() {
        guild.operated(
          state: state.guild,
          player: guild_player(state:, rules:),
          request:,
          realm_id: own_realm,
          now_ms: now.monotonic_ms,
        )
      })
    character_message.GuildTabAsked(request:, own_realm:) ->
      guild_asked(state:, asked: fn() {
        guild.tab_asked(
          state: state.guild,
          player: guild_player(state:, rules:),
          request:,
          realm_id: own_realm,
          now_ms: now.monotonic_ms,
        )
      })
    character_message.GuildDelivered(addressed:) -> {
      let #(guild, effects) =
        guild.delivered(
          state: state.guild,
          player: guild_player(state:, rules:),
          addressed:,
          now_unix_ms: step.unix_milliseconds(now:),
        )
      let #(state, outs) = guild_decided(state:, decided: #(guild, effects))
      let #(state, listed) = case list.contains(effects, guild.Mailed) {
        True -> mail_waiting(state:, rules:)
        False -> #(state, [])
      }
      #(state, list.append(outs, listed))
    }
    character_message.GuildTold(tell:) ->
      guild_decided(
        state:,
        decided: guild.told(
          state: state.guild,
          player: guild_player(state:, rules:),
          tell:,
          ignores: ignored_characters(state:),
        ),
      )
    // Taken from a leaving player too: it needs no unit, and the client has closed its window.
    character_message.GuildInviteAnswered(accepted:) ->
      guild_decided(
        state:,
        decided: guild.invite_answered(
          state: state.guild,
          player: guild_player(state:, rules:),
          accepted:,
          now_ms: now.monotonic_ms,
        ),
      )
    character_message.TradeDelivered(delivery:) ->
      trade_delivered(state:, rules:, now:, delivery:)
    character_message.Informed(asked:, own_realm:) ->
      info_asked(state:, asked:, own_realm:)
    character_message.RotationAsked(content_type:) ->
      rotation_asked(state:, rules:, now:, content_type:)
    character_message.RollRequested(request:, own_realm:) ->
      roll_requested(state:, request:, own_realm:)
    character_message.Emoted(request:) -> emoted(state:, rules:, request:)
    character_message.FlightPurchased(request:) ->
      flight_purchased(state:, rules:, request:)
    character_message.Friended(asked:, own_realm:) ->
      friendship_asked(state:, rules:, asked:, own_realm:)
    character_message.ReportAsked(asked:, own_realm:) ->
      report_asked(state:, rules:, asked:, own_realm:)
    character_message.KeysAsked(asked:) -> keys_asked(state:, rules:, asked:)
    character_message.MailEntered(own_realm:) ->
      mail_listing_asked(state:, rules:, listing: mail.PlayBegins(own_realm:))
    character_message.Presence(row:, asked:, online:) ->
      presence_read(state:, now:, row:, asked:, online:)
    character_message.InvitedPresence(name:, target:, online:) ->
      neighbour_decided(
        state:,
        effects: neighbour_invite.looked_up(
          name:,
          target:,
          online:,
          own: neighbour_sender(state:),
        ),
      )
    character_message.FriendsEntered -> friends_entered(state)
    character_message.FriendsRead(reading:, found:) ->
      friends_read(state:, rules:, now:, reading:, found:)
    character_message.WhoEntered ->
      who_decided(
        state:,
        decided: who_list.entered(
          state: state.who,
          row: listed_row(state:, rules:),
        ),
      )
    character_message.WhoAsked(request:) ->
      who_decided(
        state:,
        decided: who_list.asked(
          state: state.who,
          tables: rules.tables,
          now_ms: now.monotonic_ms,
          asker: who_row(state:, rules:),
          request:,
        ),
      )
    character_message.WhoFound(asker:, request:, found:) ->
      who_decided(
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
        False -> dropped(state:, what: "a map change")
        True -> move_taken(state:, move: way_out(state:, rules:, move:))
      }
    character_message.Fired(trigger:) -> fired(state:, trigger:)
    character_message.Faced(from:, probe:, facts:) ->
      faced(state:, rules:, now:, from:, probe:, facts:)
    character_message.UnitFailed(from:, text:, notice:, report:) ->
      case unit_end_wanted(state:, from:) {
        False -> dropped(state:, what: "a failure")
        True -> {
          let pulling = state.pulling
          last_report_taken(
            state: State(..state, unit_ended: True),
            report: Some(report),
            then: fn(state) {
              case pulling {
                Some(character.Pulling(then: after_save.Leaving(..) as then, ..)) -> {
                  let #(state, outs) =
                    final(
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
      case unit_end_wanted(state:, from:) {
        False -> dropped(state:, what: "a loss")
        True ->
          final(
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
        None -> periodic_retry_dropped(state: paused)
        Some(_) -> #(paused, [])
      }
    }
    character_message.Resume -> {
      let #(state, listed) =
        who_decided(
          state: State(..state, paused: False),
          decided: who_list.resumed(state: state.who),
        )
      let #(state, moved) =
        group_decided(state:, decided: group.resumed(group: state.group))
      let #(state, friends) = friends_entered(state)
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
    released_with_chat(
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
    visitors_group(visiting: state.visiting, effect: visit.JoinsVisitors)
  let released = list.append(joined, released)
  // A new unit shows no guild until it is told.
  case guild.nameplate(state.guild) {
    Some(shown) -> {
      let #(state, out) = guild_shown(state:, nameplate: Some(shown))
      #(state, list.append(released, [out]))
    }
    None -> #(state, released)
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
fn recall_taken(
  state state: State,
  rules rules: Rules,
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
fn leave_plot_taken(
  state state: State,
  rules rules: Rules,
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
    writing(state:, frames: [decor.result_frame(code: decor.no_home)])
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
fn map_change_taken(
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
      group_decided(state:, decided: group.departs(group: state.group))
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
fn left_behind(
  state state: State,
  unit_told unit_told: Bool,
) -> #(State, List(Out)) {
  let #(state, chat_outs) =
    chat_decided(state:, chat: state.chat, effects: chat.left(state.chat))
  let #(state, trade_outs) =
    trade_decided(state:, decided: trade.left(trade: state.trade))
  // A periodic save's wait ends with the stay (its timer is not a stay timer, for an end's wait
  // must outlast a pause and a lost map); an end's or a camp's wait goes on.
  let #(state, cancelled_wait) = periodic_retry_dropped(state:)
  #(
    State(
      ..state,
      loot_holder: loot_holder.cleared(holder: state.loot_holder),
      props: decor_prop.Away,
      friends: friend_status.left(state.friends),
      account_status: account_status.left(state.account_status),
    ),
    list.flatten([
      visitors_group(visiting: state.visiting, effect: visit.LeavesVisitors),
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
fn leave_asked(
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
fn left_answered(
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
fn leave_progressed(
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
      let #(state, uninvited) = neighbour_invite_left(state)
      let #(state, told) =
        who_decided(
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

/// The ask the character has out ended: the table says what next
/// (genesis_prime/character/character_ask), and the kind's rule reads the answer.
fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  case state.asking {
    None -> dropped(state:, what: "an answer with no ask out")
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
          trade_delivered(state:, rules:, now:, delivery:)
        character_ask.ReadBank(guild:, seq:, answer:) ->
          bank_money_answered(state:, guild:, seq:, answer:)
        character_ask.ReadGuildItems(seq:, facts:, bag:) ->
          bank_items_answered(state:, rules:, now:, facts:, seq:, bag:)
        character_ask.NoMapHolds -> left_answered(state:, rules:)
        character_ask.NotAnswered(text:) -> not_summoned(state:, text:)
        character_ask.MailUnlisted(text:) ->
          mail_told(state:, effects: mail.unlisted(text:))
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
          market_unanswered(state:, now:, asking:, intent:, text:)
        character_ask.AuctionUnanswered(asking:, intent:, text:) ->
          auction_unanswered(state:, now:, asking:, intent:, text:)
        character_ask.SaveUnanswered(outcome:, saved:) ->
          save_unanswered(state:, rules:, now:, kind:, outcome:, saved:)
        character_ask.ExpiryUnanswered(text:) -> #(state, [
          Log(level: LogWarning, text:),
          ..items_asked_later()
        ])
        character_ask.Lost(..) as next
        | character_ask.Unanswered(..) as next
        | character_ask.Stopped as next
        | character_ask.NotAsked(..) as next ->
          case character_ask.saved_then(kind:), save_held(state:) {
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

/// The store's answer to the swap this side asked for, or `Error(Nil)` when none says what
/// became of it: the trade feature tells the service and, for a swap that was stored, moves what
/// the character holds.
fn swap_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  invite invite: trades_rule.InviteRef,
  attempt attempt: Int,
  swap swap: store.TradeSwap,
  answer answer: Result(store.ItemsAnswer, Nil),
) -> #(State, List(Out)) {
  let #(outcome, lines) = case answer {
    Ok(store.ItemsSaved) -> #(trades_rule.SwapSaved, [])
    Ok(store.ItemsNotSaved) -> #(trades_rule.SwapNotSaved, [])
    Ok(store.SaveRefused(constraint:)) -> #(trades_rule.SwapNotSaved, [
      Log(level: LogError, text: "the swap broke " <> constraint),
    ])
    Error(Nil) -> #(trades_rule.SwapUnknown, [])
    Ok(store.ItemMade(..))
    | Ok(store.StacksMade(..))
    | Ok(store.Bought(..))
    | Ok(store.Sold(..))
    | Ok(store.TurnedIn(..))
    | Ok(store.DailyLoginClaimed(..))
    | Ok(store.DailyLoginAlreadyClaimed(..))
    | Ok(store.RewardTrackClaimed(..))
    | Ok(store.RewardTrackAlreadyClaimed(..))
    | Ok(store.CurrencySet(..)) -> panic as "a swap is answered saved or not"
  }
  let #(state, outs) =
    trade_answered(
      state:,
      now:,
      decided: trade.swap_stored(
        trade: state.trade,
        holdings: trade_holdings(state:, rules:),
        invite:,
        attempt:,
        swap:,
        outcome:,
        now:,
      ),
    )
  #(state, list.append(lines, outs))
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
      home_found(state:, rules:, by:, name:, seq:, facts:, answer:)
    character_ask.ReadHomeRead(rows:, facts:, answer:) ->
      home_read(state:, rules:, rows:, facts:, answer:)
    character_ask.ReadPrivacySaved(level:, seq:, answer:) ->
      privacy_saved(state:, level:, seq:, answer:)
    character_ask.ReadHomesListed(seq:, answer:) ->
      homes_listed(state:, rules:, seq:, answer:)
    character_ask.ReadNeighbourFound(by:, name:, answer:) ->
      neighbour_found(state:, by:, name:, answer:)
    character_ask.ReadNeighbouring(asked:, answer:) ->
      neighbouring_answered(state:, rules:, now:, asked:, answer:)
    character_ask.ReadTurnIn(turn_in:, facts:, seq:, answer:) ->
      turn_in_answered(state:, rules:, now:, turn_in:, facts:, seq:, answer:)
    character_ask.ReadResettingAmps(saved:, frames:, seq:, answer:) ->
      amp_reset_answered(state:, rules:, saved:, frames:, seq:, answer:)
    character_ask.ReadMovingItem(moving:, facts:, seq:, answer:) ->
      move_answered(state:, rules:, now:, moving:, facts:, seq:, answer:)
    character_ask.ReadMovingSatchel(moving:, facts:, seq:, answer:) ->
      satchel_move_answered(
        state:,
        rules:,
        now:,
        moving:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadBuying(purchase:, facts:, seq:, answer:) ->
      buy_answered(state:, rules:, now:, purchase:, facts:, seq:, answer:)
    character_ask.ReadSelling(sale:, facts:, seq:, answer:) ->
      sale_answered(state:, rules:, now:, sale:, facts:, seq:, answer:)
    character_ask.ReadRepairing(repair:, facts:, seq:, answer:) ->
      repair_answered(state:, rules:, now:, repair:, facts:, seq:, answer:)
    character_ask.ReadChangingRunes(change:, facts:, seq:, answer:) ->
      runes_answered(state:, rules:, now:, change:, facts:, seq:, answer:)
    character_ask.ReadConverting(converting:, facts:, seq:, answer:) ->
      conversion_answered(
        state:,
        rules:,
        now:,
        converting:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadGranting(grant:, answer:) ->
      grant_answered(state:, rules:, grant:, answer:)
    character_ask.ReadTakingCash(
      loot_id:,
      currency_type_id:,
      held:,
      looter_unit_id:,
      answer:,
    ) ->
      cash_taken_answered(
        state:,
        now:,
        loot_id:,
        currency_type_id:,
        held:,
        looter_unit_id:,
        answer:,
      )
    character_ask.ReadPayingFare(fare:, for:, answer:) ->
      fare_paid_answered(state:, fare:, for:, answer:)
    character_ask.ReadSpending(ref:, item:, spend:, facts:, gives:, answer:) ->
      spend_answered(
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
      save_answered(state:, rules:, now:, then:, answer:)
    character_ask.ReadLearning(messages:, answer:) ->
      learn_answered(state:, rules:, messages:, by: TaughtByPlayer, answer:)
    character_ask.ReadLearningReward(messages:, answer:) ->
      learn_answered(
        state:,
        rules:,
        messages:,
        by: TaughtByReward(now_filetime: now.filetime),
        answer:,
      )
    character_ask.ReadTradeskilling(changes:, facts:, seq:, answer:) ->
      tradeskill_answered(state:, rules:, now:, facts:, changes:, seq:, answer:)
    character_ask.ReadChangingTalents(request:, seq:, answer:) ->
      talents_answered(state:, rules:, request:, seq:, answer:)
    character_ask.ReadSavingTaxiNode(node_id:, seq:, answer:) ->
      taxi_node_answered(state:, node_id:, seq:, answer:)
    character_ask.ReadUnlocking(unlock:, seq:, answer:) ->
      unlock_answered(state:, unlock:, seq:, answer:)
    character_ask.ReadClaimingDailyLogin(placed:, answer:) ->
      daily_login_answered(state:, rules:, now:, placed:, answer:)
    character_ask.ReadClaimingRewardTrack(grow:, credits_held:, answer:) ->
      reward_track_claim_answered(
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
      account_item_take_answered(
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
      account_item_given(state:, rules:, answer:)
    character_ask.ReadBuyingOffer(seq:, account_currency_type_id:, answer:) ->
      offer_bought_answered(
        state:,
        rules:,
        seq:,
        account_currency_type_id:,
        answer:,
      )
    character_ask.ReadListingPurchases(seq:, answer:) ->
      purchases_listed(state:, seq:, answer:)
    character_ask.ReadUnlockingGeneric(item:, spend:, entries:, answer:) ->
      generic_unlock_answered(
        state:,
        rules:,
        now:,
        item:,
        spend:,
        entries:,
        answer:,
      )
    character_ask.ReadCrafting(crafted:, facts:, answer:) ->
      craft_answered(state:, rules:, now:, crafted:, facts:, answer:)
    character_ask.ReadGridCraft(save:, answer:) ->
      grid_answered(state:, rules:, now:, save:, answer:)
    character_ask.ReadGathering(gain:, facts:, answer:) ->
      gather_answered(state:, rules:, now:, gain:, facts:, answer:)
    character_ask.ReadOpeningBag(
      bag:,
      bag_after:,
      yields:,
      placed:,
      satchel:,
      answer:,
    ) ->
      loot_bag_answered(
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
      change_answered(state:, rules:, change:, seq:, place:, answer:)
    character_ask.ReadSavingAchievements(changes:, answer:) ->
      achievements_answered(state:, rules:, now:, changes:, answer:)
    character_ask.ReadClaimingPathReward(path_reward_id:, grow:, answer:) ->
      path_reward_answered(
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
      path_missions_answered(
        state:,
        missions:,
        path_experience:,
        total:,
        answer:,
      )
    character_ask.ReadBinding(bind_point_id:, answer:) ->
      bind_answered(state:, bind_point_id:, answer:)
    character_ask.ReadInfo(asked:, answer:) ->
      info_read(state:, asked:, answer:)
    character_ask.ReadFound(then:, answer:) ->
      friendship_found(state:, rules:, then:, answer:)
    character_ask.ReadListing(change:, answer:) ->
      friendship_listed(state:, change:, answer:)
    character_ask.ReadMailRecipient(draft:, facts:, seq:, answer:) ->
      mail_found(state:, rules:, draft:, facts:, seq:, answer:)
    character_ask.ReadMailSent(parcel:, facts:, seq:, answer:) ->
      mail_sent(state:, rules:, now:, parcel:, facts:, seq:, answer:)
    character_ask.ReadMailTaken(take:, facts:, seq:, answer:) ->
      mail_taken(state:, rules:, now:, take:, facts:, seq:, answer:)
    character_ask.ReadMailListed(listing:, answer:) ->
      mail_listed(state:, rules:, listing:, answer:)
    character_ask.ReadMailOpened(seq:, answer:) ->
      mail_opened(state:, seq:, answer:)
    character_ask.ReadMailDeleted(mail_ids:, seq:, answer:) ->
      mail_deleted(state:, mail_ids:, seq:, answer:)
    character_ask.ReadMarket(asking:, intent:, answer:) ->
      market_answered(state:, rules:, now:, asking:, intent:, answer:)
    character_ask.ReadAuction(asking:, intent:, answer:) ->
      auction_answered(state:, rules:, now:, asking:, intent:, answer:)
    character_ask.ReadSwap(invite:, attempt:, swap:, answer:) ->
      swap_answered(state:, rules:, now:, invite:, attempt:, swap:, answer:)
    character_ask.ReadReportSaved(answer:) ->
      report_told(state:, effects: report.saved(answer:))
    character_ask.ReadReportedPlayerFound(facts:, own_realm:, answer:) ->
      case report.found_player(facts:, own: state.character_id, answer:) {
        Ok(plan) -> report_planned(state:, plan:, own_realm:)
        Error(Nil) -> #(state, [
          Ends(
            level: LogError,
            text: "the find of the character a report names was answered with none a find has",
          ),
        ])
      }
    character_ask.ReadPlayerReportSaved(ignore:, own_realm:, answer:) ->
      player_report_saved(state:, rules:, ignore:, own_realm:, answer:)
    character_ask.ReadKeySetLoaded(set_id:, answer:) ->
      keys_told(state:, effects: keys.loaded(set_id:, answer:))
    character_ask.ReadKeySetSaved(answer:) ->
      keys_told(state:, effects: keys.saved(answer:))
    character_ask.ReadKeySetKindSaved(kind:, answer:) ->
      key_set_kind_saved(state:, kind:, answer:)
    character_ask.ReadOwnStatusSaved(write:, answer:) ->
      own_status_saved(state:, rules:, write:, answer:)
    character_ask.ReadAccountFriends(answer:) ->
      account_friends_listed(state:, rules:, now:, answer:)
    character_ask.ReadAccountFriendsWritten(sent:, answer:) ->
      account_friends_written(state:, rules:, sent:, answer:)
    character_ask.ReadAccepting(invite:, answer:) ->
      friendship_accepted(state:, invite:, answer:)
    character_ask.ReadDecor(save:, answer:) ->
      decor_answered(state:, rules:, now:, save:, answer:)
    character_ask.ReadSettling(asker: character_ask.DevCommand, answer:) ->
      settle_answered(state:, answer:)
    character_ask.ReadSettling(asker: character_ask.HousingQuest, answer:) ->
      home_answered(state:, answer:)
    character_ask.ReadSavingTitle(
      title_id:,
      received_unix_seconds:,
      source:,
      answer:,
    ) ->
      titles_answered(
        state:,
        rules:,
        title_id:,
        received_unix_seconds:,
        source:,
        answer:,
      )
    character_ask.ReadRevokingTitle(title_id:, answer:) ->
      title_revoke_answered(state:, title_id:, answer:)
    character_ask.ReadSavingShownTitle(title_id:, answer:) ->
      title_show_answered(state:, title_id:, answer:)
    character_ask.ReadFoundingGuild(founding:, held:, seq:, answer:) ->
      guild_founded(state:, rules:, now:, founding:, held:, seq:, answer:)
  }
}

/// The client asked who the character `asked.character_id` of `asked.realm` is. A realm that is
/// not this server's holds no such character here: it is answered not found with no ask. A
/// friend's or a neighbour's is answered from the who table's row or what is held of them
/// (`friends_read`); any other request asks the store for the row, and `info_read` writes the
/// answer. Every kind is answered alike (`opcode.0x599`).
fn info_asked(
  state state: State,
  asked asked: CharacterInfoRequest,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  case
    asked.realm == own_realm,
    friend_status.is_watched(
      held: state.friendships,
      neighbours: state.neighbouring.neighbours,
      character_id: asked.character_id,
    )
  {
    False, _ -> writing(state:, frames: [info.not_found(asked:)])
    True, True -> #(state, [
      ReadFriends(
        named: who_table.Characters(ids: [asked.character_id]),
        reading: friend_status.ForInfo(asked:),
      ),
    ])
    True, False -> info_stored(state:, asked:)
  }
}

/// The store is asked for the row of the character the client's 0x597 `asked` names.
fn info_stored(
  state state: State,
  asked asked: CharacterInfoRequest,
) -> #(State, List(Out)) {
  asks_store(
    state:,
    request: store.Info(
      request: store.ReadInfo(character_id: store.character_id(
        number: asked.character_id,
      )),
    ),
    kind: character_ask.Informing(asked:),
  )
}

/// The shell read the who table's rows for `reading`: a round's news, the answer to the 0x597 of
/// a friend or a neighbour, or the zones of a 0x3BF.
fn friends_read(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: friend_status.Reading,
  found found: Result(LookedUp(who.WhoPlayer), Nil),
) -> #(State, List(Out)) {
  let now_ms = step.unix_milliseconds(now:)
  case reading {
    friend_status.ForRound ->
      friends_decided(
        state:,
        decided: friend_status.round(
          state: state.friends,
          held: state.friendships,
          neighbours: state.neighbouring.neighbours,
          found:,
          now_ms:,
          realm_id: rules.realm_id,
        ),
      )
    friend_status.ForInfo(asked:) -> {
      let #(friends, answer) =
        friend_status.informed(state: state.friends, asked:, found:, now_ms:)
      let state = State(..state, friends:)
      case answer {
        friend_status.Answered(row:, online:) ->
          writing(state:, frames: [
            info.answer(row:, realm: asked.realm, online:, now_ms:),
          ])
        friend_status.Lookup(row:) -> #(state, [Online(row:, asked:)])
        friend_status.Unread -> info_stored(state:, asked:)
      }
    }
    friend_status.ForAccountRound ->
      account_status_decided(
        state:,
        decided: account_status.round(
          state: state.account_status,
          found:,
          now_ms:,
          realm_id: rules.realm_id,
        ),
      )
    friend_status.ForAccountLocations(asked:) ->
      account_status_carried(
        state:,
        effects: account_status.zones(asked:, found:, realm_id: rules.realm_id),
      )
    friend_status.ForLocations(asked:, accounts:) -> {
      let #(state, outs) =
        friends_decided(
          state:,
          decided: friend_status.locations(
            state: state.friends,
            asked:,
            found:,
            now_ms:,
          ),
        )
      // The account friends' rows are read once the character friends' are answered, as a
      // read of the who table ends the step.
      let read = case accounts {
        [] -> []
        [_, ..] -> [
          ReadFriends(
            named: who_table.Accounts(
              ids: list.map(accounts, fn(friend) { friend.1 }),
            ),
            reading: friend_status.ForAccountLocations(asked: accounts),
          ),
        ]
      }
      #(state, list.append(outs, read))
    }
  }
}

/// What the client asks of the friends window beyond the entries' adds and removals: the zones
/// of friends (0x3BF), read from the who table, a note set by name (0x3C8), the six requests of
/// the player's own status (`own_status`) and the four of the neighbour list. The unit forwards
/// each, and each is settled first, for an ask ends the step.
fn friend_window_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  asked asked: FriendWindowAsked,
) -> #(State, List(Out)) {
  let #(state, outs) = case asked {
    friend_window_asked.FriendshipLocationsRequest(message:) -> {
      let asked =
        friend_status.asked_friends(
          held: state.friendships,
          own_realm: rules.realm_id,
          identities: message.identities,
        )
      #(state, [
        ReadFriends(
          named: who_table.Characters(
            ids: list.map(asked, fn(friend) { friend.1 }),
          ),
          reading: friend_status.ForLocations(
            asked:,
            accounts: account_status.asked(
              state: state.account_status,
              friendship_ids: message.account_friendship_ids,
            ),
          ),
        ),
      ])
    }
    friend_window_asked.FriendshipSetNoteByName(message:) ->
      friendship_asked(
        state:,
        rules:,
        asked: friendship.SetsNoteByName(message:),
        own_realm: rules.realm_id,
      )
    friend_window_asked.AccountSetPresence(message:) ->
      own_status_asked(state:, rules:, asked: own_status.SetsPresence(message:))
    friend_window_asked.AccountSetAutoReplies(message:) ->
      own_status_asked(state:, rules:, asked: own_status.SetsReplies(message:))
    friend_window_asked.AccountSetDisplayName(message:) ->
      own_status_asked(
        state:,
        rules:,
        asked: own_status.SetsDisplayName(message:),
      )
    friend_window_asked.AccountSetPublicNote(message:) ->
      own_status_asked(
        state:,
        rules:,
        asked: own_status.SetsPublicNote(message:),
      )
    friend_window_asked.AccountSetIgnoreStrangers(message:) ->
      own_status_asked(
        state:,
        rules:,
        asked: own_status.SetsIgnoreStrangers(message:),
      )
    friend_window_asked.FriendshipSetLock(message:) ->
      own_status_asked(state:, rules:, asked: own_status.SetsLock(message:))
    friend_window_asked.AccountFriendInviteByEmail(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.InvitesByEmail(message:),
      )
    friend_window_asked.AccountFriendInviteByFriend(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.InvitesFriend(message:),
      )
    friend_window_asked.AccountFriendInviteAnswer(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.Answers(message:),
      )
    friend_window_asked.AccountFriendInviteSeen(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.Sees(message:),
      )
    friend_window_asked.AccountFriendRemove(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.Removes(message:),
      )
    friend_window_asked.AccountFriendPrivateNoteSet(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.SetsNote(message:),
      )
    friend_window_asked.NeighbourInviteRequest(message:) ->
      neighbour_invite_asked(state:, rules:, message:)
    friend_window_asked.NeighbourInviteAnswer(message:) ->
      neighbour_invite_answered(state:, rules:, accept: message.accept)
    friend_window_asked.NeighbourEvictRequest(message:) ->
      neighbour_judged(
        state:,
        rules:,
        judged: neighbours.evict_asked(
          neighbours: state.neighbouring.neighbours,
          message:,
          own_realm: rules.realm_id,
        ),
      )
    friend_window_asked.NeighbourLevelRequest(message:) ->
      neighbour_judged(
        state:,
        rules:,
        judged: neighbours.level_asked(
          neighbours: state.neighbouring.neighbours,
          message:,
          own_realm: rules.realm_id,
        ),
      )
  }
  #(state, [ToLink(link_message.Settled(seq:, frames: [])), ..outs])
}

/// One of the client's requests about the player's own status: the rule's answer and what it
/// saves. The chat takes the state held, for the mark on the player's lines.
fn own_status_asked(
  state state: State,
  rules rules: Rules,
  asked asked: own_status.Asked,
) -> #(State, List(Out)) {
  let AccountId(account_id) = rules.account_id
  let #(status, effects) =
    own_status.asked(state: state.status, asked:, account_id:)
  let chat = chat.presence_set(chat: state.chat, presence: status.presence)
  own_status_decided(state: State(..state, status:, chat:), rules:, effects:)
}

/// The log lines, the frames and the save of the own status rule's effects, in that order.
fn own_status_decided(
  state state: State,
  rules rules: Rules,
  effects effects: List(own_status.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, writes) =
    sorted(effects:, by: fn(effect) {
      case effect {
        own_status.Log(level:, text:) -> AsLine(level:, text:)
        own_status.Send(frame:) -> AsFrame(frame:)
        own_status.Save(write:) -> AsCarried(write)
      }
    })
  let #(state, written) = writing(state:, frames:)
  let #(state, asked) = case writes {
    [] -> #(state, [])
    [write, ..] ->
      asks_store(
        state:,
        request: own_status.request(
          write:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.SavingOwnStatus(write:),
      )
  }
  #(state, list.flatten([logs, written, asked]))
}

/// The store's answer to the save of a value of the player's own status.
fn own_status_saved(
  state state: State,
  rules rules: Rules,
  write write: own_status.Write,
  answer answer: store.OwnStatusAnswer,
) -> #(State, List(Out)) {
  let AccountId(account_id) = rules.account_id
  let #(status, effects) =
    own_status.saved(state: state.status, write:, answer:, account_id:)
  own_status_decided(state: State(..state, status:), rules:, effects:)
}

/// The client's request for the rotation of `content_type`: the frame of the rotation it is
/// told, or nothing (`reward_rotation`).
fn rotation_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  content_type content_type: Int,
) -> #(State, List(Out)) {
  writing(
    state:,
    frames: reward_rotation.frames_at(
      tables: rules.tables,
      numbers: rules.numbers,
      quests: state.quests,
      level: state.loaded.level,
      at_ms: step.unix_milliseconds(now:),
      content_type:,
    ),
  )
}

/// The store's answer of a character's row, read for the info request `asked`. The ask ends here.
/// A row found is looked up in the registry (`Online`), and `presence_read` writes the answer; a
/// row that is not found is answered not found at once, and a row whose name the answer cannot
/// hold is not cut: it is answered not found too, and the row is logged.
fn info_read(
  state state: State,
  asked asked: CharacterInfoRequest,
  answer answer: store.InfoAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.InfoNotFound -> writing(state:, frames: [info.not_found(asked:)])
    store.InfoFound(info: row) ->
      case list.length(bit_stream.utf16_units(row.name)) > info.name_limit {
        True -> {
          let #(state, outs) = writing(state:, frames: [info.not_found(asked:)])
          #(state, [
            Log(
              level: LogWarning,
              text: "the character info lookup: the name of character "
                <> int.to_string(store.character_id_number(row.character_id))
                <> " is over "
                <> int.to_string(info.name_limit)
                <> " units and is not sent",
            ),
            ..outs
          ])
        }
        False -> #(state, [Online(row:, asked:)])
      }
  }
}

/// The client asked to add a character to its friend, ignore or rival list by name or identity, to
/// remove one by identity or by name, or to set the note of an entry. The rule answers a request
/// it can judge at once (a refusal, or a type it does not handle) with no ask, and writes at once
/// a removal, an add by identity, a note or a retype whose entry the held list or the message
/// names; an add or a removal by name asks the store to find the name, and `friendship_found`
/// reads the answer.
fn friendship_asked(
  state state: State,
  rules rules: Rules,
  asked asked: friendship.Asked,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  case
    friendship.plan(
      asked:,
      own_realm:,
      realm_name: rules.realm_name,
      own: state.character_id,
      held: state.friendships,
    )
  {
    friendship.Settled(effects:) -> friendship_told(state:, effects:)
    friendship.Find(then:) ->
      asks_store(
        state:,
        request: friendship.find_request(request: friendship.requested(then:)),
        kind: character_ask.Finding(then:),
      )
    friendship.WriteAtOnce(change:) -> friendship_write(state:, rules:, change:)
    friendship.InvitesAccount(name:, note:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.InvitesByName(name:, note:),
      )
    friendship.Answers(message:) ->
      case
        friend_invite.answered(
          invites: state.invites,
          friendships: state.friendships,
          message:,
        )
      {
        friend_invite.Settled(invites:, effects:) ->
          invite_decided(state:, invites:, effects:)
        friend_invite.Accepting(invites:, held:, effects:) -> {
          let #(state, decided) = invite_decided(state:, invites:, effects:)
          let #(state, asked) =
            asks_store(
              state:,
              request: store.Friendships(request: store.AcceptFriendship(
                accepter: own_party(state:, rules:),
                inviter: store.AcceptParty(
                  account_id: held.sender.account_id,
                  character_id: store.character_id(
                    number: held.sender.character_id,
                  ),
                  session_epoch: held.sender.epoch,
                ),
                limit: friendship.list_limit,
              )),
              kind: character_ask.Accepting(invite: held),
            )
          #(state, list.append(decided, asked))
        }
      }
  }
}

/// The client's mail request with the facts the unit read. The rule answers a request it can
/// judge at once (a refusal, or an open or delete that needs no write) with no ask; any other
/// asks the store: the find of the recipient of a send, the take, the mark of the mail read, or
/// the delete. The intent is settled by the step that answers it.
fn mail_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: mail.Asked,
) -> #(State, List(Out)) {
  case
    mail.plan(
      asked:,
      state: state.mail,
      tables: rules.tables,
      realm_name: rules.realm_name,
    )
  {
    mail.Planned(plan:) -> mail_planned(state:, rules:, seq:, facts:, plan:)
    mail.ReadsPlayer(plan:) -> {
      use player <- with_mail_player(state:, rules:, facts:)
      mail_planned(state:, rules:, seq:, facts:, plan: plan(player))
    }
  }
}

/// Carries out the plan of the client's mail request.
fn mail_planned(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  plan plan: mail.Plan,
) -> #(State, List(Out)) {
  case plan {
    mail.Settled(effects:) -> mail_settled(state:, seq:, effects:)
    mail.Find(draft:) ->
      asks_store(
        state:,
        request: mail.find_request(draft:),
        kind: character_ask.FindingMailRecipient(draft:, facts:, seq:),
      )
    mail.Taking(take:) ->
      asks_store(
        state:,
        request: mail.take_request(
          take:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          credits_held: currency.credits(currencies: state.currencies),
        ),
        kind: character_ask.TakingMail(take:, facts:, seq:),
      )
    mail.MarkRead(mail_ids:) ->
      asks_store(
        state:,
        request: mail.open_request(
          mail_ids:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.OpeningMail(seq:),
      )
    mail.Remove(mail_ids:) ->
      asks_store(
        state:,
        request: mail.delete_request(
          mail_ids:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.DeletingMail(mail_ids:, seq:),
      )
  }
}

/// What the mail rule reads of the player now, against the mailboxes of the facts the intent
/// came with, or the end of the connection for bags the tables cannot size.
fn with_mail_player(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  then then: fn(mail.Player) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  case inventory.size(items: state.items, tables: rules.tables) {
    Error(refusal) ->
      mail_unreadable(
        state:,
        text: "a mail met bags no size is read of: "
          <> inventory.describe(refusal:),
      )
    Ok(bag_size) ->
      then(mail.Player(
        character_id: state.character_id,
        account_id: rules.account_id,
        faction_id: state.loaded.faction_id,
        items: state.items,
        offered: trade.offered(trade: state.trade, items: state.items),
        credits: currency.credits(currencies: state.currencies),
        bag_size:,
        allowed: allowances_of(state:, rules:),
        mailboxes: mail.mailboxes_in_reach(
          facts:,
          player: standing_of(state:, place: facts.place),
          tables: rules.tables,
        ),
      ))
  }
}

/// The end of the connection for a mail request the server cannot go on with, which is a bug of
/// the server.
fn mail_unreadable(
  state state: State,
  text text: String,
) -> #(State, List(Out)) {
  #(state, [Ends(level: LogError, text:)])
}

/// The store's answer to the find of a mail's recipient: a refusal is told, and a recipient
/// found is sent the mail, which is the one more ask the send makes.
fn mail_found(
  state state: State,
  rules rules: Rules,
  draft draft: mail.Draft,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  use player <- with_mail_player(state:, rules:, facts:)
  case mail.found(draft:, player:, tables: rules.tables, answer:) {
    Ok(mail.Refused(effects:)) -> mail_settled(state:, seq:, effects:)
    Ok(mail.Deliver(parcel:)) ->
      asks_store(
        state:,
        request: mail.send_request(
          parcel:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          credits_held: player.credits,
        ),
        kind: character_ask.SendingMail(parcel:, facts:, seq:),
      )
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the find of a mail's recipient was answered with none a find has",
      )
  }
}

/// The store's answer to the save of a send (`mail.sent`).
fn mail_sent(
  state state: State,
  rules rules: Rules,
  now now: Now,
  parcel parcel: mail.Parcel,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case
    mail.sent(
      parcel:,
      state: state.mail,
      items: state.items,
      credits_held: currency.credits(currencies: state.currencies),
      answer:,
    )
  {
    Ok(moved) -> mail_moved(state:, rules:, now:, facts:, seq:, moved:)
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the save of a mail was answered with none a save has",
      )
  }
}

/// The store's answer to a take (`mail.taken`).
fn mail_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  take take: mail.Take,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case
    mail.taken(
      take:,
      state: state.mail,
      items: state.items,
      credits_held: currency.credits(currencies: state.currencies),
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      answer:,
    )
  {
    Ok(moved) -> mail_moved(state:, rules:, now:, facts:, seq:, moved:)
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "a take from a mail was answered with none a take has",
      )
  }
}

/// What the answer to a write that moved goods leaves: the mails held, the items and the
/// credits are taken together, and the change ends as every item change does (`items_left`),
/// with the effects on other characters after it.
fn mail_moved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  moved moved: mail.Moved,
) -> #(State, List(Out)) {
  let #(logs, frames, chats) = mail_parts(effects: moved.effects)
  let held_before = state.items
  let #(state, outs) =
    items_left(
      state: State(..state, mail: moved.state),
      rules:,
      now:,
      facts:,
      seq: Some(seq),
      left: ItemsLeft(
        logs:,
        frames:,
        items: moved.items,
        currencies: currency.with_amount(
          currencies: state.currencies,
          currency_type_id: currency.credits_type,
          total: moved.credits,
        ),
        buyback: state.buyback,
        spend_answered: None,
        timer: fn(after) { items_timer(before: held_before, after:, now:) },
      ),
    )
  #(state, list.append(outs, chats))
}

/// The client's inbox asked of the store, which first brings home the mail nobody can receive.
fn mail_listing_asked(
  state state: State,
  rules rules: Rules,
  listing listing: mail.Listing,
) -> #(State, List(Out)) {
  asks_store(
    state:,
    request: mail.listing_request(
      listing:,
      state: state.mail,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    ),
    kind: character_ask.ListingMail(listing:),
  )
}

/// A mail was saved for the player: the inbox is read again. Before the entry's listing nothing
/// is asked, as that listing shows every mail.
fn mail_waiting(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  case state.mail {
    mail.NotListed -> #(state, [])
    mail.Listed(..) ->
      mail_listing_asked(state:, rules:, listing: mail.MailCame)
  }
}

/// The store's answer to a listing (`mail.listed`).
fn mail_listed(
  state state: State,
  rules rules: Rules,
  listing listing: mail.Listing,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case mail.listed(listing:, state: state.mail, tables: rules.tables, answer:) {
    Ok(#(held, effects)) -> {
      let #(state, told) =
        mail_told(state: State(..state, mail: held), effects:)
      // The entry's listing is followed by the read of the account's friends; a later listing
      // is not.
      case listing {
        mail.PlayBegins(..) -> {
          let #(state, asked) = account_friends_read(state:, rules:)
          #(state, list.append(told, asked))
        }
        mail.MailCame -> #(state, told)
      }
    }
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the read of the due mail was answered with none it asks for",
      )
  }
}

/// The store's answer to the mark of mail as read.
fn mail_opened(
  state state: State,
  seq seq: Int,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case mail.opened(answer:) {
    Ok(effects) -> mail_settled(state:, seq:, effects:)
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the mark of mail as read was answered with none it asks for",
      )
  }
}

/// The store's answer to the delete of mail.
fn mail_deleted(
  state state: State,
  mail_ids mail_ids: List(Int),
  seq seq: Int,
  answer answer: store.MailAnswer,
) -> #(State, List(Out)) {
  case mail.deleted(mail_ids:, state: state.mail, answer:) {
    Ok(#(held, effects)) ->
      mail_settled(state: State(..state, mail: held), seq:, effects:)
    Error(Nil) ->
      mail_unreadable(
        state:,
        text: "the delete of mail was answered with none it asks for",
      )
  }
}

/// A mail request answered with no item change: the intent is settled with the effects' lines
/// and frames.
fn mail_settled(
  state state: State,
  seq seq: Int,
  effects effects: List(mail.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, chats) = mail_parts(effects:)
  let #(state, outs) =
    intent_settled(state:, seq:, before: logs, frames:, told: quiet, copied: [])
  #(state, list.append(outs, chats))
}

// ---- the commodity exchange ----

/// What the commodity rule reads of the player now: the broker's window is held only for a
/// request that came with the unit's facts.
fn market_player(
  state state: State,
  rules rules: Rules,
  facts facts: Option(unit_facts.Facts),
) -> commodity.Player {
  commodity.Player(
    character_id: state.character_id,
    account_id: rules.account_id,
    session_epoch: state.saves.session_epoch,
    credits: currency.credits(currencies: state.currencies),
    items: state.items,
    materials: state.materials,
    offered: trade.offered(trade: state.trade, items: state.items),
    allowed: allowances_of(state:, rules:),
    order_limit: reward_property.commodity_order_limit(
      tables: rules.tables,
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
    ),
    broker: case facts {
      None -> False
      Some(facts) ->
        interaction.broker_held(
          window: state.window,
          player: standing_of(state:, place: facts.place),
          facts:,
          tables: rules.tables,
        )
    },
  )
}

/// The client's commodity request: a refusal is answered at once, any other asks the store, and
/// the intent stays unsettled until the answer.
fn market_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: MarketAsked,
) -> #(State, List(Out)) {
  let player = market_player(state:, rules:, facts: Some(facts))
  case commodity.asked(asked:, player:, tables: rules.tables) {
    commodity.Settled(effects:) ->
      market_told(state:, timer: OfMarket, seq: Some(seq), effects:)
    commodity.Ask(request:, asking:) ->
      asks_store(
        state:,
        request: store.Market(request:),
        kind: character_ask.Marketing(asking:, intent: Some(#(seq, facts))),
      )
  }
}

/// The expiry timer: the orders are settled (`commodity.due`).
fn market_due(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  let #(market, request, asking) =
    commodity.due(
      state: state.market,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    )
  asks_store(
    state: State(..state, market:),
    request: store.Market(request:),
    kind: character_ask.Marketing(asking:, intent: None),
  )
}

/// The store's answer to a commodity ask (`commodity.answered`): what it leaves of the items,
/// the satchel and the credits is taken as any item change is, and the letters made for the
/// player have its mail listed again.
fn market_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  asking asking: commodity.Asking,
  intent intent: Option(#(Int, unit_facts.Facts)),
  answer answer: store.MarketAnswer,
) -> #(State, List(Out)) {
  let held =
    commodity.Held(
      items: state.items,
      materials: state.materials,
      credits: currency.credits(currencies: state.currencies),
    )
  case
    commodity.answered(
      asking:,
      character_id: state.character_id,
      state: state.market,
      held:,
      tables: rules.tables,
      now_ms: now.monotonic_ms,
      answer:,
    )
  {
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "a commodity ask was answered with none it asks for",
      ),
    ])
    Ok(left) ->
      market_left(
        state: State(
          ..state,
          market: left.state,
          materials: left.held.materials,
        ),
        rules:,
        now:,
        intent:,
        changed: case left.held == held {
          True -> None
          False -> Some(#(left.held.items, left.held.credits))
        },
        timer: OfMarket,
        effects: left.effects,
      )
  }
}

/// A market's answer carried out, `state` already holding what the market itself keeps: the
/// items and the credits it `changed` are taken as any item change is, and the letters made for
/// the player have its mail listed again.
fn market_left(
  state state: State,
  rules rules: Rules,
  now now: Now,
  intent intent: Option(#(Int, unit_facts.Facts)),
  changed changed: Option(#(List(store.HeldItem), Int)),
  timer timer: Deadline,
  effects effects: List(commodity.Effect),
) -> #(State, List(Out)) {
  let seq = option.map(intent, fn(intent) { intent.0 })
  let #(state, outs) = case intent, changed {
    Some(#(_, facts)), Some(#(items, credits)) -> {
      let #(logs, frames, carried) = market_parts(effects:, timer:)
      let held_before = state.items
      let #(state, outs) =
        items_left(
          state:,
          rules:,
          now:,
          facts:,
          seq:,
          left: ItemsLeft(
            logs:,
            frames:,
            items:,
            currencies: currency.with_amount(
              currencies: state.currencies,
              currency_type_id: currency.credits_type,
              total: credits,
            ),
            buyback: state.buyback,
            spend_answered: None,
            timer: fn(after) { items_timer(before: held_before, after:, now:) },
          ),
        )
      #(state, list.append(outs, carried))
    }
    _, _ -> market_told(state:, timer:, seq:, effects:)
  }
  let #(state, listed) = case list.contains(effects, commodity.ListMail) {
    True -> mail_waiting(state:, rules:)
    False -> #(state, [])
  }
  #(state, list.append(outs, listed))
}

/// A read or a settlement that got no answer: the intent is settled with nothing.
fn market_unanswered(
  state state: State,
  now now: Now,
  asking asking: commodity.Asking,
  intent intent: Option(#(Int, unit_facts.Facts)),
  text text: String,
) -> #(State, List(Out)) {
  let #(market, effects) =
    commodity.unanswered(
      asking:,
      state: state.market,
      text:,
      now_ms: now.monotonic_ms,
    )
  market_told(
    state: State(..state, market:),
    timer: OfMarket,
    seq: option.map(intent, fn(intent) { intent.0 }),
    effects:,
  )
}

/// A market rule's effects carried out, settling the client's intent `seq` when they answer
/// one; its timer is `timer`.
fn market_told(
  state state: State,
  timer timer: Deadline,
  seq seq: Option(Int),
  effects effects: List(commodity.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, carried) = market_parts(effects:, timer:)
  let #(state, outs) = case seq {
    Some(seq) ->
      intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    None -> {
      let #(state, written) = writing(state:, frames:)
      #(state, list.append(logs, written))
    }
  }
  #(state, list.append(outs, carried))
}

/// The log lines, the frames and what the connection carries out of a market rule's effects,
/// each in order.
fn market_parts(
  effects effects: List(commodity.Effect),
  timer timer: Deadline,
) -> #(List(Out), List(Frame), List(Out)) {
  sorted(effects:, by: fn(effect) {
    case effect {
      commodity.Log(level:, text:) -> AsLine(level:, text:)
      commodity.Send(frame:) -> AsFrame(frame:)
      commodity.Chat(effect:) -> AsCarried(carried: Chatted(effect:))
      commodity.Timer(move:) -> AsCarried(carried: MovesDeadline(timer:, move:))
      commodity.ListMail -> AsNothing
    }
  })
}

// ---- the auction house ----

/// What the auction rule reads of the player now: the auctioneer's window is held only for a
/// request that came with the unit's facts.
fn auction_player(
  state state: State,
  rules rules: Rules,
  facts facts: Option(unit_facts.Facts),
) -> auction.Player {
  let system = reward_property.hybrid_system
  let tier = reward_property.signature_tier
  auction.Player(
    character_id: state.character_id,
    account_id: rules.account_id,
    session_epoch: state.saves.session_epoch,
    credits: currency.credits(currencies: state.currencies),
    items: state.items,
    offered: trade.offered(trade: state.trade, items: state.items),
    allowed: allowances_of(state:, rules:),
    listing_limit: reward_property.auction_listing_limit(
      tables: rules.tables,
      system:,
      tier:,
    ),
    bid_limit: reward_property.auction_bid_limit(
      tables: rules.tables,
      system:,
      tier:,
    ),
    auctioneer: case facts {
      None -> False
      Some(facts) ->
        interaction.auctioneer_held(
          window: state.window,
          player: standing_of(state:, place: facts.place),
          facts:,
          tables: rules.tables,
        )
    },
  )
}

/// The client's auction request: what needs no store is answered at once, any other asks the
/// store, and the intent stays unsettled until the answer.
fn auction_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: AuctionAsked,
) -> #(State, List(Out)) {
  let player = auction_player(state:, rules:, facts: Some(facts))
  case auction.asked(asked:, player:, tables: rules.tables) {
    auction.Settled(effects:) ->
      market_told(state:, timer: OfAuction, seq: Some(seq), effects:)
    auction.Ask(request:, asking:) ->
      asks_store(
        state:,
        request: store.AuctionHouse(request:),
        kind: character_ask.Auctioning(asking:, intent: Some(#(seq, facts))),
      )
  }
}

/// The end timer: the auctions are settled (`auction.due`).
fn auction_due(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  let #(auction, request, asking) =
    auction.due(
      state: state.auction,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      tables: rules.tables,
    )
  asks_store(
    state: State(..state, auction:),
    request: store.AuctionHouse(request:),
    kind: character_ask.Auctioning(asking:, intent: None),
  )
}

/// The store's answer to an auction ask (`auction.answered`), carried out as the exchange's.
fn auction_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  asking asking: auction.Asking,
  intent intent: Option(#(Int, unit_facts.Facts)),
  answer answer: store.AuctionAnswer,
) -> #(State, List(Out)) {
  let held =
    auction.Held(
      items: state.items,
      credits: currency.credits(currencies: state.currencies),
    )
  case
    auction.answered(
      asking:,
      character_id: state.character_id,
      state: state.auction,
      held:,
      tables: rules.tables,
      now_ms: now.monotonic_ms,
      answer:,
    )
  {
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "an auction ask was answered with none it asks for",
      ),
    ])
    Ok(left) ->
      market_left(
        state: State(..state, auction: left.state),
        rules:,
        now:,
        intent:,
        changed: case left.held == held {
          True -> None
          False -> Some(#(left.held.items, left.held.credits))
        },
        timer: OfAuction,
        effects: left.effects,
      )
  }
}

/// A search or a settlement that got no answer: the intent is settled with what the rule
/// answers without the store.
fn auction_unanswered(
  state state: State,
  now now: Now,
  asking asking: auction.Asking,
  intent intent: Option(#(Int, unit_facts.Facts)),
  text text: String,
) -> #(State, List(Out)) {
  let #(auction, effects) =
    auction.unanswered(
      asking:,
      state: state.auction,
      text:,
      now_ms: now.monotonic_ms,
    )
  market_told(
    state: State(..state, auction:),
    timer: OfAuction,
    seq: option.map(intent, fn(intent) { intent.0 }),
    effects:,
  )
}

/// The log lines, the frames and the chat effects of the mail rule's effects, each in order.
fn mail_parts(
  effects effects: List(mail.Effect),
) -> #(List(Out), List(Frame), List(Out)) {
  sorted(effects:, by: fn(effect) {
    case effect {
      mail.Log(level:, text:) -> AsLine(level:, text:)
      mail.Send(frame:) -> AsFrame(frame:)
      mail.Chat(effect:) -> AsCarried(carried: Chatted(effect:))
      mail.Timer(move:) ->
        AsCarried(carried: MovesDeadline(timer: OfMail, move:))
    }
  })
}

/// The log lines, the frames and the chat effects of the mail rule's effects, in that order: the
/// lines first, as the other rules' effects are, then the frames behind a pending level.
fn mail_told(
  state state: State,
  effects effects: List(mail.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, chats) = mail_parts(effects:)
  let #(state, written) = writing(state:, frames:)
  #(state, list.flatten([logs, written, chats]))
}

/// The client sent a bug report or a suggestion. The rule logs a refusal at once with no ask; a
/// report that passes asks the store to save it, and the client expects no answer to either.
fn report_asked(
  state state: State,
  rules rules: Rules,
  asked asked: report.Asked,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  report_planned(
    state:,
    plan: report.plan(
      asked:,
      own: state.character_id,
      own_realm:,
      invites: state.invites.held,
      tables: rules.tables,
    ),
    own_realm:,
  )
}

/// What the report rule's plan leads to: a log at once, the find of the character a typed name
/// names, or the save of the report.
fn report_planned(
  state state: State,
  plan plan: report.Plan,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  case plan {
    report.Settled(effects:) -> report_told(state:, effects:)
    report.FindPlayer(name:, facts:) ->
      asks_store(
        state:,
        request: friendship.find_request(request: friendship.Request(
          name:,
          mark: friendship.Ignore,
          note: "",
          own_realm:,
        )),
        kind: character_ask.FindingReportedPlayer(facts:, own_realm:),
      )
    report.SavePlayer(draft:) ->
      asks_store(
        state:,
        request: report.save_player_request(
          draft:,
          character_id: state.character_id,
        ),
        kind: character_ask.SavingPlayerReport(
          ignore: case draft.facts.ignore_permanently {
            True ->
              Some(
                friendship.AddsByIdentity(message: FriendshipAddByIdentity(
                  realm_id: own_realm,
                  character_id: store.character_id_number(
                    draft.reported_character_id,
                  ),
                  friendship_type: ignore_type,
                  note: "",
                )),
              )
            False -> None
          },
          own_realm:,
        ),
      )
    report.Save(draft:) ->
      asks_store(
        state:,
        request: report.save_request(draft:, character_id: state.character_id),
        kind: character_ask.SavingReport,
      )
  }
}

/// The client's friendship type of an ignore entry, which a report that asks to ignore the
/// reported player adds.
const ignore_type = 1

/// The store's answer to the save of a report about a player: its log line, and, when the row is
/// saved and the report asked to ignore the player, the ignore entry the friendship rule adds as
/// it does for the client's own add (the entry's refusals and its entry frame are the client's
/// usual ones).
fn player_report_saved(
  state state: State,
  rules rules: Rules,
  ignore ignore: Option(friendship.Asked),
  own_realm own_realm: Int,
  answer answer: store.SupportAnswer,
) -> #(State, List(Out)) {
  let report.Told(effects:, saved:) = report.player_saved(answer:)
  let #(state, logged) = report_told(state:, effects:)
  case saved, ignore {
    True, Some(asked) -> {
      let #(state, outs) = friendship_asked(state:, rules:, asked:, own_realm:)
      #(state, list.append(logged, outs))
    }
    _, _ -> #(state, logged)
  }
}

/// The log lines of the report rule's effects, in order.
fn report_told(
  state state: State,
  effects effects: List(report.Effect),
) -> #(State, List(Out)) {
  #(
    state,
    list.map(effects, fn(effect) {
      let report.Log(level:, text:) = effect
      Log(level:, text:)
    }),
  )
}

/// The client asked for a key set, saved one or chose the set it uses. A refusal is logged at
/// once with no ask, and the client expects no answer to it; a request that passes asks the store,
/// and the load's answer is the 0x056F the client is sent.
fn keys_asked(
  state state: State,
  rules rules: Rules,
  asked asked: keys.Asked,
) -> #(State, List(Out)) {
  case
    keys.plan(
      asked:,
      tables: rules.tables,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    )
  {
    keys.Settled(effects:) -> keys_told(state:, effects:)
    keys.Load(set_id:, request:) ->
      asks_store(state:, request:, kind: character_ask.LoadingKeySet(set_id:))
    keys.Save(request:) ->
      asks_store(state:, request:, kind: character_ask.SavingKeySet)
    keys.Choose(kind:, request:) ->
      asks_store(state:, request:, kind: character_ask.SavingKeySetKind(kind:))
  }
}

/// The log lines and the frames of the key bindings rule's effects, in that order.
fn keys_told(
  state state: State,
  effects effects: List(keys.Effect),
) -> #(State, List(Out)) {
  let logs =
    list.filter_map(effects, fn(effect) {
      case effect {
        keys.Log(level:, text:) -> Ok(Log(level:, text:))
        keys.Send(..) -> Error(Nil)
      }
    })
  let frames =
    list.filter_map(effects, fn(effect) {
      case effect {
        keys.Send(frame:) -> Ok(frame)
        keys.Log(..) -> Error(Nil)
      }
    })
  let #(state, written) = writing(state:, frames:)
  #(state, list.append(logs, written))
}

/// The store's answer to the save of the kind of key set the client chose: a kind saved is the
/// kind the character holds, any other answer is logged and changes nothing.
fn key_set_kind_saved(
  state state: State,
  kind kind: Int,
  answer answer: store.KeySetsAnswer,
) -> #(State, List(Out)) {
  let held = case answer {
    store.KeySetSaved ->
      State(
        ..state,
        loaded: store.Character(..state.loaded, input_key_set: kind),
      )
    store.KeySetLoaded(..) | store.KeySetNotHeld | store.KeySetRefused(..) ->
      state
  }
  keys_told(state: held, effects: keys.saved(answer:))
}

/// The store's answer to the find of a name. The ask ends here: a refusal is told, and a character
/// found is written, which is the one more ask the request makes (no path asks a third time).
fn friendship_found(
  state state: State,
  rules rules: Rules,
  then then: friendship.Then,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  case
    friendship.found(
      then:,
      own: state.character_id,
      held: state.friendships,
      answer:,
    )
  {
    Ok(friendship.Refused(effects:)) -> friendship_told(state:, effects:)
    Ok(friendship.Write(change:)) -> friendship_write(state:, rules:, change:)
    Ok(friendship.Invite(request:, other:)) -> {
      let #(invites, effects) =
        friend_invite.start(
          invites: state.invites,
          sender: friend_tell.Sender(
            realm_id: request.own_realm,
            character_id: store.character_id_number(id: state.character_id),
            name: state.loaded.name,
            class_id: state.loaded.class_id.value,
            path_id: state.loaded.path,
            level: state.loaded.level,
            account_id: rules.account_id,
            epoch: state.saves.session_epoch,
          ),
          from: rules.connection,
          name: request.name,
          note: request.note,
          other:,
        )
      invite_decided(state:, invites:, effects:)
    }
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the find of a character by name was answered with none a find has",
      ),
    ])
  }
}

/// The store is asked to write `change` for the character, fenced by its login's epoch.
fn friendship_write(
  state state: State,
  rules rules: Rules,
  change change: friendship.Change,
) -> #(State, List(Out)) {
  asks_store(
    state:,
    request: friendship.write_request(
      change:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    ),
    kind: character_ask.Listing(change:),
  )
}

/// The store's answer to the write of an entry. The ask ends here: the held list and the frames
/// are the rule's (`friendship.listed`).
fn friendship_listed(
  state state: State,
  change change: friendship.Change,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  case friendship.listed(change:, held: state.friendships, answer:) {
    Ok(friendship.Listed(held:, effects:)) -> {
      let before = state.friendships
      let #(state, told) =
        friendship_told(state: State(..state, friendships: held), effects:)
      let #(invites, dropped) =
        friend_invite.entries_changed(
          invites: state.invites,
          before:,
          after: held,
        )
      let #(state, invited) = invite_decided(state:, invites:, effects: dropped)
      #(state, list.append(told, invited))
    }
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the write of a friend, ignore or rival entry was answered with none a write has",
      ),
    ])
  }
}

/// The store's answer to the accept of the held invite `invite`. The ask ends here: the rows the
/// store wrote are listed and sent, a refusal is told to both sides (`friend_invite.accept_answered`).
fn friendship_accepted(
  state state: State,
  invite invite: friend_invite.Held,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  case
    friend_invite.accept_answered(
      invites: state.invites,
      friendships: state.friendships,
      held: invite,
      answer:,
    )
  {
    Ok(friend_invite.Decided(invites:, friendships:, effects:)) ->
      invite_decided(state: State(..state, friendships:), invites:, effects:)
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the accept of a friend invite was answered with none an accept has",
      ),
    ])
  }
}

// ---- account friends ----

/// The character as a write that fences it by its login names it.
fn own_party(state state: State, rules rules: Rules) -> store.AcceptParty {
  store.AcceptParty(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
  )
}

/// One of the client's requests about the account's friends, or an invite by name the friendship
/// rule passed: the rule answers it, or asks the store to write it (`account_friends.asked`).
fn account_friends_asked(
  state state: State,
  rules rules: Rules,
  asked asked: account_friends.Asked,
) -> #(State, List(Out)) {
  case
    account_friends.asked(
      state: state.account_friends,
      asked:,
      actor: own_party(state:, rules:),
      own_realm: rules.realm_id,
      friendships: state.friendships,
      friend_name: friend_status.named(state: state.friends, character_id: _),
    )
  {
    account_friends.Settled(state: held, effects:) ->
      account_friends_decided(
        state: State(..state, account_friends: held),
        effects:,
      )
    account_friends.Writes(state: held, request:, sent:) ->
      asks_store(
        state: State(..state, account_friends: held),
        request: store.AccountFriends(request:),
        kind: character_ask.WritingAccountFriends(sent:),
      )
  }
}

/// The log lines and the frames of the account friends rule's effects, in that order.
fn account_friends_decided(
  state state: State,
  effects effects: List(account_friends.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, _) =
    sorted(effects:, by: fn(effect) {
      case effect {
        account_friends.Log(level:, text:) -> AsLine(level:, text:)
        account_friends.Send(frame:) -> AsFrame(frame:)
      }
    })
  let #(state, written) = writing(state:, frames:)
  #(state, list.append(logs, written))
}

/// The account's friends and invites asked of the store, to send the client what differs.
fn account_friends_read(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  asks_store(
    state:,
    request: store.AccountFriends(request: store.LoadAccountFriends(
      account_id: rules.account_id,
    )),
    kind: character_ask.ListingAccountFriends,
  )
}

/// The store's answer to that read (`account_friends.listed`).
fn account_friends_listed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  answer answer: store.AccountFriendsAnswer,
) -> #(State, List(Out)) {
  case
    account_friends.listed(
      state: state.account_friends,
      answer:,
      account_id: rules.account_id,
      now_ms: step.unix_milliseconds(now:),
    )
  {
    Ok(account_friends.Listed(state: held, effects:, friends:)) -> {
      let #(state, sent) =
        account_friends_decided(
          state: State(..state, account_friends: held),
          effects:,
        )
      let #(state, rounds) =
        account_status_decided(
          state:,
          decided: account_status.listed(state: state.account_status, friends:),
        )
      #(state, list.append(sent, rounds))
    }
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the read of the account's friends was answered with none a read has",
      ),
    ])
  }
}

/// The store's answer to a write of the account's friends: the frames, the tells of the other
/// account's characters and then the read of the player's own list, which ends the step.
fn account_friends_written(
  state state: State,
  rules rules: Rules,
  sent sent: account_friends.Sent,
  answer answer: store.AccountFriendsAnswer,
) -> #(State, List(Out)) {
  case
    account_friends.written(
      state: state.account_friends,
      sent:,
      answer:,
      account_id: rules.account_id,
    )
  {
    Ok(account_friends.Done(state: held, effects:, tell:, reads:)) -> {
      // A friend the write removed is forgotten here, before the list is read again.
      let status =
        account_status.kept(
          state: state.account_status,
          friendship_ids: account_friends.held_friendships(held),
        )
      let #(state, decided) =
        account_friends_decided(
          state: State(..state, account_friends: held, account_status: status),
          effects:,
        )
      let told =
        list.flat_map(tell, name_told(
          name: _,
          tell: friend_tell.AccountFriendsChanged,
        ))
      let #(state, read) = case reads {
        True -> account_friends_read(state:, rules:)
        False -> #(state, [])
      }
      #(state, list.flatten([decided, told, read]))
    }
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "a write of the account's friends was answered with none it has",
      ),
    ])
  }
}

/// What tells the character this name a tell that awaits no answer
/// (`friend_invite.told_by_name`).
fn name_told(name name: String, tell tell: friend_tell.Tell) -> List(Out) {
  list.map(friend_invite.told_by_name(name:, tell:), fn(effect) {
    Invited(effect:)
  })
}

/// The invites a step left and what it decided: the lines first, as the other rules' effects
/// are, then the frames behind a pending level, then the watches, tells and timers in the order
/// made.
fn invite_decided(
  state state: State,
  invites invites: friend_invite.Invites,
  effects effects: List(friend_invite.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, carried) =
    sorted(effects:, by: fn(effect) {
      case effect {
        friend_invite.Log(level:, text:) -> AsLine(level:, text:)
        friend_invite.Send(frame:) -> AsFrame(frame:)
        friend_invite.Shell(effect:) -> AsCarried(Invited(effect:))
      }
    })
  let #(state, written) = writing(state: State(..state, invites:), frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// What a friend tell from another connection leaves: an invite for this player, a reply to
/// an invite this player sent, or a tell of the neighbour links.
fn friend_told(
  state state: State,
  rules rules: Rules,
  tell tell: friend_tell.Tell,
) -> #(State, List(Out)) {
  let own = store.character_id_number(id: state.character_id)
  case tell {
    friend_tell.Invite(..) -> {
      let #(invites, effects) =
        friend_invite.invitee_told(
          invites: state.invites,
          friendships: state.friendships,
          blocked: state.status.stored.friend_requests_blocked,
          tell:,
        )
      invite_decided(state:, invites:, effects:)
    }
    friend_tell.Held(..) | friend_tell.Refused(..) | friend_tell.Accepted(..) -> {
      let friend_invite.Decided(invites:, friendships:, effects:) =
        friend_invite.sender_told(
          invites: state.invites,
          friendships: state.friendships,
          own:,
          tell:,
        )
      invite_decided(state: State(..state, friendships:), invites:, effects:)
    }
    // Dropped by a player that does not visit that home.
    friend_tell.HomeChanged(residence_id:) ->
      case visit.stood_on(visit: state.visiting, own: None) {
        Some(held) if held.residence_id == residence_id ->
          visit_changed(state:, change: nothing_placed)
        Some(_) | None -> #(state, [])
      }
    friend_tell.AccountFriendsChanged ->
      case account_friends.reads_on_tell(state: state.account_friends) {
        True -> account_friends_read(state:, rules:)
        False -> #(state, [])
      }
    friend_tell.Neighbour(tell:) -> {
      let neighbour_invite.Told(state: neighbouring, card:, effects:) =
        neighbour_invite.told(
          tell:,
          state: state.neighbouring,
          own: neighbour_sender(state:),
          realm_id: rules.realm_id,
        )
      neighbour_decided(
        state: neighbouring_now(state:, neighbouring:, card:),
        effects:,
      )
    }
  }
}

// ---- neighbours ----

/// The character as the tells of the neighbour links name it.
fn neighbour_sender(state state: State) -> neighbour_tell.Sender {
  neighbour_tell.Sender(
    character_id: store.character_id_number(id: state.character_id),
    name: state.loaded.name,
  )
}

/// The character holding these neighbours and this invite; `card` is the row of a neighbour
/// that has just joined the list, which the status rounds hold.
fn neighbouring_now(
  state state: State,
  neighbouring neighbouring: neighbour_invite.State,
  card card: Option(store.CharacterInfo),
) -> State {
  State(..state, neighbouring:, friends: case card {
    Some(card) -> friend_status.carded(state: state.friends, card:)
    None -> state.friends
  })
}

/// What a neighbour rule decided, as outs: the lines first, then the frames, then the tells
/// and the invite's timer in the order made.
fn neighbour_decided(
  state state: State,
  effects effects: List(neighbours.Effect),
) -> #(State, List(Out)) {
  let timer = fn(move) {
    AsCarried([MovesDeadline(timer: OfNeighbourInvite, move:)])
  }
  let #(logs, frames, carried) =
    sorted(effects:, by: fn(effect) {
      case effect {
        neighbours.Log(level:, text:) -> AsLine(level:, text:)
        neighbours.Send(frame:) -> AsFrame(frame:)
        neighbours.Tell(name:, tell:) ->
          AsCarried(name_told(name:, tell: friend_tell.Neighbour(tell:)))
        neighbours.StartsTimer ->
          timer(deadline_timer.StartDeadlineTimer(
            after_ms: neighbour_invite.timeout_ms,
          ))
        neighbours.CancelsTimer -> timer(deadline_timer.CancelDeadlineTimer)
      }
    })
  let #(state, written) = writing(state:, frames:)
  #(state, list.flatten([logs, written, list.flatten(carried)]))
}

/// The client's 0x512: a refusal, or the store is asked whose home it names.
fn neighbour_invite_asked(
  state state: State,
  rules rules: Rules,
  message message: NeighbourInviteRequest,
) -> #(State, List(Out)) {
  case
    neighbour_invite.asked(
      message:,
      own: neighbour_sender(state:),
      has_home: option.is_some(state.residence),
      own_realm: rules.realm_id,
    )
  {
    neighbour_invite.Refused(frame:) -> writing(state:, frames: [frame])
    neighbour_invite.Finds(by:, name:) ->
      asks_store(
        state:,
        request: store.Homes(store.FindHome(by:, reader: state.character_id)),
        kind: character_ask.FindingNeighbour(by:, name:),
      )
  }
}

/// The store's answer about the player an invite names.
fn neighbour_found(
  state state: State,
  by by: store.HomeBy,
  name name: String,
  answer answer: Option(store.HomeAnswer),
) -> #(State, List(Out)) {
  let found =
    neighbour_invite.found(
      answer:,
      by:,
      name:,
      neighbours: state.neighbouring.neighbours,
      ignored_ids: ignored_characters(state:),
    )
  let #(state, outs) = case found {
    neighbour_invite.Stops(frame:) -> writing(state:, frames: [frame])
    neighbour_invite.LooksUp(name:, target:) -> #(state, [
      LooksUpInvited(name:, target:),
    ])
  }
  #(state, list.append(unanswered_logged(answer:), outs))
}

/// The client's 0x513.
fn neighbour_invite_answered(
  state state: State,
  rules rules: Rules,
  accept accept: Int,
) -> #(State, List(Out)) {
  case
    neighbour_invite.answered(
      accept:,
      state: state.neighbouring,
      own: neighbour_sender(state:),
    )
  {
    neighbour_invite.Settled(state: neighbouring, effects:) ->
      neighbour_decided(state: State(..state, neighbouring:), effects:)
    neighbour_invite.Accepting(state: neighbouring, inviter:, effects:) -> {
      let #(state, decided) =
        neighbour_decided(state: State(..state, neighbouring:), effects:)
      let #(state, asked) =
        asks_store(
          state:,
          request: store.Neighbours(request: store.AcceptNeighbour(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            inviter: store.character_id(number: inviter.character_id),
            limit: neighbours.limit,
          )),
          kind: character_ask.Neighbouring(asked: character_ask.AcceptingInvite(
            inviter:,
          )),
        )
      #(state, list.append(decided, asked))
    }
  }
}

/// A refusal of an evict or a level, or the store is asked to write it.
fn neighbour_judged(
  state state: State,
  rules rules: Rules,
  judged judged: neighbours.Judged,
) -> #(State, List(Out)) {
  let asks = fn(request, asked) {
    asks_store(
      state:,
      request: store.Neighbours(request:),
      kind: character_ask.Neighbouring(asked:),
    )
  }
  case judged {
    neighbours.Refused(frame:) -> writing(state:, frames: [frame])
    neighbours.Evicts(neighbour:) ->
      asks(
        store.EvictNeighbour(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          neighbour: store.character_id(number: neighbour.character_id),
        ),
        character_ask.Evicting(neighbour:),
      )
    neighbours.Sets(neighbour:, level:) ->
      asks(
        store.SetNeighbourLevel(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          neighbour: store.character_id(number: neighbour.character_id),
          level:,
        ),
        character_ask.Leveling(neighbour:, level:),
      )
  }
}

/// The store's answer to the write of a change of the neighbour links.
fn neighbouring_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  asked asked: character_ask.NeighbourAsk,
  answer answer: store.NeighbourAnswer,
) -> #(State, List(Out)) {
  let listed = state.neighbouring.neighbours
  let realm_id = rules.realm_id
  let cardless = fn(changed: #(List(neighbours.Neighbour), _)) {
    #(changed.0, None, changed.1)
  }
  let changed = case asked {
    character_ask.AcceptingInvite(inviter:) -> {
      let player = who_row(state:, rules:)
      neighbour_invite.accept_answered(
        answer:,
        neighbours: listed,
        inviter:,
        card: store.CharacterInfo(
          character_id: state.character_id,
          name: player.name,
          faction_id: player.faction_id,
          class_id: state.loaded.class_id,
          path: player.path,
          level: player.level,
          last_saved_ms: step.unix_milliseconds(now:),
        ),
        realm_id:,
      )
    }
    character_ask.Evicting(neighbour:) ->
      neighbours.evicted(
        neighbours: listed,
        neighbour:,
        own: neighbour_sender(state:),
        answer:,
        realm_id:,
      )
      |> result.map(cardless)
    character_ask.Leveling(neighbour:, level:) ->
      neighbours.level_saved(
        neighbours: listed,
        neighbour:,
        level:,
        answer:,
        realm_id:,
      )
      |> result.map(cardless)
  }
  case changed {
    Ok(#(listed, card, effects)) ->
      neighbour_decided(
        state: neighbouring_now(
          state:,
          neighbouring: neighbour_invite.State(
            ..state.neighbouring,
            neighbours: listed,
          ),
          card:,
        ),
        effects:,
      )
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the write of a neighbour link was answered with none it has",
      ),
    ])
  }
}

/// The invite held ends as the character camps or no map takes it, and the inviter is told.
fn neighbour_invite_left(state state: State) -> #(State, List(Out)) {
  let #(neighbouring, effects) =
    neighbour_invite.left(
      state: state.neighbouring,
      own: neighbour_sender(state:),
    )
  neighbour_decided(state: State(..state, neighbouring:), effects:)
}

/// The log lines and the frames of the friendship rule's effects, in order: the lines first, as
/// the other rules' effects are, then the frames behind a pending level.
fn friendship_told(
  state state: State,
  effects effects: List(friendship.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, _) =
    sorted(effects:, by: fn(effect) {
      case effect {
        friendship.Log(level:, text:) -> AsLine(level:, text:)
        friendship.Send(frame:) -> AsFrame(frame:)
      }
    })
  let #(state, written) = writing(state:, frames:)
  #(state, list.append(logs, written))
}

/// The shell read whether the character of `row` is online: the 0x0599 is written, and for a
/// friend the client is held to have been told it.
fn presence_read(
  state state: State,
  now now: Now,
  row row: store.CharacterInfo,
  asked asked: CharacterInfoRequest,
  online online: Bool,
) -> #(State, List(Out)) {
  let friends =
    friend_status.presented(
      state: state.friends,
      held: state.friendships,
      neighbours: state.neighbouring.neighbours,
      asked:,
      row:,
      online:,
    )
  writing(state: State(..state, friends:), frames: [
    info.answer(
      row:,
      realm: asked.realm,
      online:,
      now_ms: step.unix_milliseconds(now:),
    ),
  ])
}

/// A `!summon` that started no creature: one system line "not summoned: " and the reason, the
/// character's own frame, so it waits for a pending level and is written after the 0x1c2 that
/// answered the `!summon` line. A summon the map started writes nothing: the creature's own
/// 0x262 is the answer.
fn not_summoned(state state: State, text text: String) -> #(State, List(Out)) {
  writing(state:, frames: [
    chat.system_line_frame(text: "not summoned: " <> text),
  ])
}

/// Why the map refused a summon, in words for the player.
fn not_summoned_text(reason reason: map_message.NotSummoned) -> String {
  case reason {
    map_message.NoPlayerHere -> "the player is not in the map"
    map_message.CreatureRefused(refusal:) -> spawn.describe_refusal(refusal:)
    map_message.CreatureNotStarted(..) -> "the creature did not start"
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
    character_ask.LeavingMap(..) -> left_answered(state:, rules:)
    character_ask.Summoning(..) ->
      case answer {
        map_message.NotSummoned(reason:) ->
          not_summoned(state:, text: not_summoned_text(reason:))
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
      reset_answered(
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

/// A save of the player's place is over, whatever its answer: `lines` are what the answer said,
/// and what follows is `then`. A camp goes on to the map's leave (the unit's leave was given at
/// the camp's start); every other save is the host's to go on from (`SaveDone`).
fn after_save(
  state state: State,
  then then: after_save.AfterSave,
  lines lines: List(Out),
) -> #(State, List(Out)) {
  case then {
    after_save.Camped -> {
      let #(state, asked) =
        leave_asked(state:, then: character_ask.ToCharacterSelect)
      #(state, list.append(lines, asked))
    }
    after_save.Playing | after_save.Leaving(..) | after_save.Rejoining(..) -> #(
      state,
      list.append(lines, [SaveDone(then:)]),
    )
  }
}

/// The store's answer to a save of the player's place. An end's, a periodic and a camp's save's
/// answer is decided by `save_retry.decide` (`decided`); what a rejoin's says is logged, and the
/// save is over.
fn save_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  then then: after_save.AfterSave,
  answer answer: store.MoveAnswer,
) -> #(State, List(Out)) {
  // A save the store answered as saved is the last acknowledged one, so a later save that
  // repeats it is not sent (a periodic one).
  let state = case answer {
    store.PlaceSaved ->
      State(..state, saves: character.acknowledge_asked(saves: state.saves))
    store.NothingSaved
    | store.PlaceRefused(..)
    | store.QuestLogRefused(..)
    | store.ActionSetRefused(..)
    | store.HealthRefused
    | store.ExperienceRefused -> state
  }
  let lines =
    list.map(character_ask.saved(answer:), fn(effect) {
      case effect {
        character_ask.Fault(text:) -> Log(level: LogError, text:)
        character_ask.Note(text:) -> Log(level: LogInfo, text:)
      }
    })
  let outcome = character_ask.save_outcome(answer:)
  case then {
    after_save.Playing | after_save.Leaving(..) | after_save.Camped ->
      decided(
        state:,
        rules:,
        now:,
        then:,
        outcome:,
        saved: character_ask.NotSaved,
        lines:,
      )
    after_save.Rejoining(..) ->
      after_save(state: State(..state, retry: None), then:, lines:)
  }
}

/// A save of the player's place that got no answer. An end's, a periodic and a camp's save are
/// decided by `save_retry.decide`; a rejoin's is warned of and goes on, or waits for the stop.
fn save_unanswered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  kind kind: character_ask.Kind,
  outcome outcome: save_retry.Outcome,
  saved saved: character_ask.Saved,
) -> #(State, List(Out)) {
  // The store may have committed this save: what it holds is no longer the last acknowledged
  // one, so no later save is taken for a repeat of that.
  let state =
    State(..state, saves: character.forget_acknowledged(saves: state.saves))
  case character_ask.saved_then(kind:) {
    Some(after_save.Playing as then)
    | Some(after_save.Leaving(..) as then)
    | Some(after_save.Camped as then) ->
      decided(state:, rules:, now:, then:, outcome:, saved:, lines: [])
    Some(after_save.Rejoining(..) as then) -> {
      let state = State(..state, retry: None)
      case outcome == save_retry.StoppedWaiting {
        True -> #(state, [WaitsForTheStop])
        False ->
          after_save(state:, then:, lines: [
            Log(
              level: LogWarning,
              text: character_ask.unsaved_line(
                saved:,
                reason: save_retry.reason(outcome:),
              ),
            ),
          ])
      }
    }
    None -> panic as "only a save is decided by the retry rule"
  }
}

/// What an end's, a periodic or a camp's save does at `outcome`, as `save_retry.decide` says:
/// asked again after a wait (the request stays in `retry` and the connection's retry timer is
/// started, after a cancel, since a started timer id that is running ends the connection), over
/// with its `lines`, or given up with a warning that says whether the place was saved. A periodic
/// save the server's stop interrupted is over and the player goes on until the stop comes, which
/// saves fresh; a camp's stops the connection's wait. A paused character asks no periodic save
/// again: its claim begins a new stay.
fn decided(
  state state: State,
  rules rules: Rules,
  now now: Now,
  then then: after_save.AfterSave,
  outcome outcome: save_retry.Outcome,
  saved saved: character_ask.Saved,
  lines lines: List(Out),
) -> #(State, List(Out)) {
  let why = case then {
    after_save.Playing -> save_retry.Periodic
    after_save.Leaving(..) -> save_retry.End
    after_save.Camped -> save_retry.Camp
    after_save.Rejoining(..) -> panic as "a rejoin's save is not asked again"
  }
  let held = state.retry
  let state = State(..state, retry: None)
  let tries = case held {
    Some(character.Retry(tries:, ..)) -> tries
    None -> 1
  }
  let gives_up = fn(reason) {
    after_save(
      state:,
      then:,
      lines: list.append(lines, [
        Log(
          level: LogWarning,
          text: character_ask.unsaved_line(saved:, reason:),
        ),
      ]),
    )
  }
  case
    save_retry.decide(
      why:,
      outcome:,
      time_left_ms: time_left_ms(rules:, now:),
      tries:,
    ),
    held
  {
    save_retry.Done, _ ->
      case outcome == save_retry.StoppedWaiting {
        True ->
          case why {
            save_retry.Camp -> #(state, [StopsWaiting])
            save_retry.Periodic | save_retry.End -> #(state, [WaitsForTheStop])
          }
        False -> after_save(state:, then:, lines:)
      }
    save_retry.Retry(after_ms:), Some(character.Retry(request:, ..)) ->
      case state.paused && why == save_retry.Periodic {
        True -> gives_up(save_retry.reason(outcome:))
        False -> #(
          State(
            ..state,
            retry: Some(character.Retry(request:, then:, tries:, saved:)),
          ),
          list.append(lines, [CancelsSaveRetry, StartsSaveRetry(after_ms:)]),
        )
      }
    save_retry.Retry(..), None -> gives_up(save_retry.reason(outcome:))
    save_retry.GiveUp(reason:), _ -> gives_up(reason)
  }
}

/// The time an end has left, in milliseconds: none for a save that belongs to no end.
fn time_left_ms(rules rules: Rules, now now: Now) -> Int {
  case rules.ending_by_ms {
    Some(by_ms) -> by_ms - now.monotonic_ms
    None -> 0
  }
}

/// Whether an end's save is held: asked, or waiting to be asked again. Nothing else saves the
/// place then, for a save of any other kind takes a higher number and supersedes the request
/// the end's notice waits for.
fn end_save_held(state state: State) -> Bool {
  case state.retry {
    Some(character.Retry(then: after_save.Leaving(..), ..)) -> True
    Some(_) | None -> False
  }
}

/// A periodic save waiting to be asked again is dropped with its timer; an end's is kept, for
/// its notice waits for it, and a camp's, for the player leaves after it.
fn periodic_retry_dropped(state state: State) -> #(State, List(Out)) {
  case state.retry, save_held(state:) {
    Some(_), False -> #(State(..state, retry: None), [CancelsSaveRetry])
    Some(_), True | None, _ -> #(state, [])
  }
}

/// Whether an end's or a camp's save is held: it outlasts a pause, a lost map and the stay's end.
fn save_held(state state: State) -> Bool {
  end_save_held(state:) || character.camp_held(state.retry)
}

/// What a log says when a report would be saved while an end's or a camp's save is held.
const held_save_line =
  "a save is held, so no other save is made and the held one is the one waited for"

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
    player: guild_player(state:, rules:),
    watch:,
    end:,
  )
  |> result.map(guild_decided(state:, decided: _))
  |> result.lazy_or(fn() {
    custom_channels.watch_ended(
      state: state.channels,
      player: channel_player(state:, rules:),
      watch:,
      end:,
    )
    |> result.map(channels_decided(state:, decided: _))
  })
  |> result.lazy_or(fn() {
    trade.watch_ended(trade: state.trade, watch:)
    |> result.map(trade_decided(state:, decided: _))
  })
  |> result.lazy_or(fn() {
    group.watch_ended(group: state.group, watch:, end:)
    |> result.map(group_decided(state:, decided: _))
  })
  |> result.lazy_or(fn() {
    use #(invites, effects) <- result.map(friend_invite.watch_ended(
      invites: state.invites,
      watch:,
    ))
    invite_decided(state:, invites:, effects:)
  })
  |> result.lazy_or(fn() {
    use #(chat, effects) <- result.map(chat.watch_ended(
      chat: state.chat,
      watch:,
    ))
    chat_decided(state:, chat:, effects:)
  })
}

/// The card the group feature shows of this character, with the realm's name and the characters
/// of this realm it ignores. The member record's other values are sent as 0.
fn group_player(
  state state: State,
  rules rules: Rules,
  own_realm own_realm: Int,
) -> group.Player {
  group.Player(
    connection: rules.connection,
    card: groups_rule.Card(
      identity: groups_rule.Identity(
        realm_id: own_realm,
        character_id: store.character_id_number(id: state.character_id),
      ),
      details: group_character.GroupCharacter(
        name: state.loaded.name,
        faction_id: state.loaded.faction_id,
        race_id: state.loaded.race_id.value,
        class_id: state.loaded.class_id.value,
        sex: state.loaded.gender,
        level: state.loaded.level,
        effective_level: state.loaded.level,
        path: state.loaded.path,
        unnamed_bits: 0,
        member_id: 0,
        stat_1: group.no_stat,
        stat_2: group.no_stat,
        stat_3: group.no_stat,
        stat_4: group.no_stat,
        stat_5: group.no_stat,
        mentoring_realm_id: 0,
        mentoring_character_id: 0,
        unnamed_value_a: 0,
        word_1: 0,
        word_2: 0,
        word_3: 0,
        word_4: 0,
        word_5: 0,
        word_6: 0,
        word_7: 0,
        word_8: 0,
        word_9: 0,
        word_10: 0,
        word_11: 0,
        word_12: 0,
        place: group_place.GroupPlace(
          realm_id: own_realm,
          world_id: 0,
          map_id: 0,
          phase_id: 0,
        ),
        unnamed_flag: 0,
        unnamed_value_b: 0,
        unnamed_value_c: 0,
        entries: [],
      ),
    ),
    realm_name: rules.realm_name,
    ignored: ignored_characters(state:),
  )
}

/// A message of the feature `instance` (`instance.take`), forwarded by the unit: it is settled
/// first, for a move or an ask ends the step.
fn instance_taken(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: InstanceAsked,
) -> #(State, List(Out)) {
  let settled = fn(frames) { ToLink(link_message.Settled(seq:, frames:)) }
  let decision =
    instance.take(
      tables: rules.tables,
      asked:,
      life: facts.life,
      stands: state.group.stands,
      group_id: group.held_id(group: state.group),
      leads: group.leads(group: state.group),
    )
  case decision {
    instance.Answers(frames:) -> #(state, [settled(frames)])
    instance.Refuses(why:) -> #(state, [
      Log(level: LogWarning, text: why <> " was refused"),
      settled([]),
    ])
    instance.Tells(group_id:, result:) -> #(state, [
      settled(operation_result(state:, group_id:, result:)),
    ])
    instance.RemovesNow -> {
      let #(state, outs) =
        group_decided(state:, decided: group.leave_asked(group: state.group))
      #(state, [settled([]), ..outs])
    }
    instance.SyncsTo(copy:) -> {
      let #(state, outs) = synced_to(state:, rules:, facts:, copy:)
      #(state, [settled([]), ..outs])
    }
    instance.ResetsAll ->
      reset_next(
        state:,
        asker: character_ask.ByCommand(seq:),
        worlds: dungeon.worlds(rules.tables),
        kept: False,
      )
    instance.NotTheLeader -> #(state, [
      settled([
        chat.system_line_frame(
          text: "only the leader of your group can reset its instances",
        ),
      ]),
    ])
  }
}

/// A message of the feature `finder` (`finder.asked`), forwarded by the unit.
fn finder_taken(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: FinderAsked,
) -> #(State, List(Out)) {
  let player =
    finder.Player(
      tables: rules.tables,
      level: state.loaded.level,
      class_id: state.loaded.class_id.value,
      dead: facts.life.dead,
      stands: state.group.stands,
    )
  let #(decided, effects) =
    group.finder_asked(
      group: state.group,
      connection: rules.connection,
      card: fn(own_realm) { group_player(state:, rules:, own_realm:).card },
      player:,
      asked:,
    )
  // A frame written here answers the client's message, so it settles it.
  let #(_, answers, rest) =
    sorted(effects:, by: fn(effect) {
      case effect {
        group.Send(frame:) -> AsFrame(frame:)
        group.Log(..)
        | group.Shell(..)
        | group.Chats(..)
        | group.CopiesToUnit(..)
        | group.MovesOut
        | group.Enters(..) -> AsCarried(effect)
      }
    })
  let #(state, outs) = group_decided(state:, decided: #(decided, rest))
  #(state, [ToLink(link_message.Settled(seq:, frames: answers)), ..outs])
}

/// 0x443 about the player itself, none before it entered the world.
fn operation_result(
  state state: State,
  group_id group_id: Int,
  result result: GroupActionResult,
) -> List(Frame) {
  case group.me(group: state.group) {
    None -> []
    Some(member) -> [group.operation_result(group_id:, member:, result:)]
  }
}

/// Sync to Group: the move to the start of the dungeon in the group's copy, which the join
/// starts when it is not running.
fn synced_to(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  copy copy: MapId,
) -> #(State, List(Out)) {
  let start = {
    use built <- result.try(dungeon.by_world(
      tables: rules.tables,
      world_id: copy.world_id,
    ))
    dungeon.start(tables: rules.tables, dungeon: built)
  }
  case state.paused, state.leaving, start {
    False, None, Ok(place) -> {
      let state = way_back_held(state:, rules:, facts:, copy:)
      let stand = residence_map.stand(tables: rules.tables, map: copy)
      let #(state, departed) =
        group_decided(
          state:,
          decided: group.syncs(group: state.group, copy:, stand:),
        )
      let #(state, moved) =
        map_change_taken(
          state:,
          place:,
          health: Some(facts.life.saved_health),
          told: None,
          kind: character_message.Ordered,
        )
      #(state, list.append(departed, moved))
    }
    _, _, _ -> #(state, [
      Log(
        level: LogInfo,
        text: "a sync to the group of a player that is moving",
      ),
    ])
  }
}

/// The player walked into the entrance of the dungeon `world_id`, or clicked its transport: whether its owner's copy is
/// in use is asked, for the dialog of the visit. The answer goes to the unit, which alone
/// knows whether the visit goes on: the character takes no message while its ask is out, so its
/// unit, its group and a leave are then as they are now.
fn entrance_asked(
  state state: State,
  rules rules: Rules,
  from from: UnitAddress,
  visit visit: Int,
  world_id world_id: Int,
  return_location_id return_location_id: Option(Int),
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(from != state.unit, fn() {
    dropped(state:, what: "an entrance's question")
  })
  // A clicked transport's place is kept, to return the player to it. A dialog closed without
  // entering leaves it, and the next click or recall replaces it. An entrance walked into names
  // no row, and the load refuses a dungeon whose return row is missing (dungeon.requirements).
  let kept =
    return_location_id
    |> option.to_result(Nil)
    |> result.try(start_place.place_of_row(tables: rules.tables, location_id: _))
  let state = case kept {
    Ok(place) ->
      State(
        ..state,
        saves: character.Saves(..state.saves, return_place: Some(place)),
      )
    Error(Nil) -> state
  }
  let kind = character_ask.Visiting(visit:)
  #(State(..state, asking: Some(kind)), [
    AskCopy(
      map: own_copy(state:, world_id:),
      message: map_message.InUse(saved_at_unix_ms: None),
      kind:,
    ),
  ])
}

/// The copy of the dungeon `world_id` that the player, or its group, would enter.
fn own_copy(state state: State, world_id world_id: Int) -> MapId {
  MapId(
    world_id:,
    instance: residence_map.copy_instance(
      character_id: state.character_id,
      group_id: group.held_id(group: state.group),
    ),
  )
}

/// The Reset button of the entrance's dialog: only the group's leader, or a player alone,
/// resets the copy.
fn reset_asked(
  state state: State,
  from from: UnitAddress,
  visit visit: Int,
  world_id world_id: Int,
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(from != state.unit, fn() {
    dropped(state:, what: "a reset")
  })
  let asker = character_ask.ByDialog(visit:)
  case group.leads(group: state.group) {
    True -> reset_next(state:, asker:, worlds: [world_id], kept: False)
    False -> #(state, [
      ToUnit(unit_message.ResetAnswered(
        from: state.address,
        visit:,
        world_id:,
        done: False,
      )),
    ])
  }
}

/// The first of the dungeons `worlds` is asked to reset the player's copy. With none left the
/// command is answered by one line, which says whether any copy was `kept`.
fn reset_next(
  state state: State,
  asker asker: character_ask.ResetAsker,
  worlds worlds: List(Int),
  kept kept: Bool,
) -> #(State, List(Out)) {
  case worlds, asker {
    [world_id, ..rest], _ -> {
      let kind = character_ask.Resetting(asker:, world_id:, rest:, kept:)
      #(State(..state, asking: Some(kind)), [
        AskCopy(
          map: own_copy(state:, world_id:),
          message: map_message.ResetCopy(unless_made_since_unix_ms: reset_since(
            asker,
          )),
          kind:,
        ),
      ])
    }
    [], character_ask.ByCommand(seq:) -> {
      let text = case kept {
        True -> "not every instance was reset"
        False -> "your instances were reset"
      }
      #(state, [
        ToLink(
          link_message.Settled(seq:, frames: [chat.system_line_frame(text:)]),
        ),
      ])
    }
    [], character_ask.ByDialog(..) | [], character_ask.ByMatch(..) -> #(
      state,
      [],
    )
  }
}

/// What a reset asked by `asker` leaves alone: a match's, a copy made new since its start.
fn reset_since(asker: character_ask.ResetAsker) -> Option(Int) {
  case asker {
    character_ask.ByMatch(started_unix_ms:, ..) -> Some(started_unix_ms)
    character_ask.ByDialog(..) | character_ask.ByCommand(..) -> None
  }
}

/// The copy's answer to a reset: the dialog that asked is told of it, and the command goes on to
/// the next dungeon.
fn reset_answered(
  state state: State,
  asker asker: character_ask.ResetAsker,
  world_id world_id: Int,
  rest rest: List(Int),
  kept kept: Bool,
  done done: Bool,
) -> #(State, List(Out)) {
  case asker {
    character_ask.ByCommand(..) ->
      reset_next(state:, asker:, worlds: rest, kept: kept || !done)
    // A copy that would not reset is entered as it is.
    character_ask.ByMatch(copy:, ..) ->
      fired(state:, trigger: character_message.MatchMove(copy:))
    character_ask.ByDialog(visit:) -> #(state, [
      ToUnit(unit_message.ResetAnswered(
        from: state.address,
        visit:,
        world_id:,
        done:,
      )),
    ])
  }
}

/// The group feature's new state and what it decided, as outs in the order made.
fn group_decided(
  state state: State,
  decided decided: #(group.State, List(group.Effect)),
) -> #(State, List(Out)) {
  let #(group, effects) = decided
  // A group's copy is counted in the state, so it is made before the effects are sorted.
  let #(state, parts) =
    list.map_fold(effects, State(..state, group:), fn(state, effect) {
      case effect {
        group.Log(level:, text:) -> #(state, AsLine(level:, text:))
        group.Send(frame:) -> #(state, AsFrame(frame:))
        group.Shell(effect:) -> #(state, AsCarried(Grouped(effect:)))
        group.Chats(news:) -> #(
          state,
          AsFrame(frame: chat.party_frame(chat: state.chat, news:)),
        )
        group.MovesOut -> #(
          state,
          AsCarried(ToUnit(unit_message.MovedOut(from: state.address))),
        )
        group.Enters(..) -> #(state, AsNothing)
        group.CopiesToUnit(group_id:) -> {
          let #(state, out, _) =
            copy_sent(state:, change: GroupChanged(group_id:), before: [])
          #(state, AsCarried(out))
        }
      }
    })
  let #(logs, frames, carried) = sorted(effects: parts, by: fn(part) { part })
  let #(state, written) = writing(state:, frames:)
  // A move into a match's copy asks the unit, so it is decided after the rest.
  list.fold(
    effects,
    #(state, list.flatten([logs, written, carried])),
    fn(done, effect) {
      case effect {
        group.Enters(copy:, entering:) -> {
          let #(state, outs) = entering_match(state: done.0, copy:, entering:)
          #(state, list.append(done.1, outs))
        }
        group.Log(..)
        | group.Send(..)
        | group.Shell(..)
        | group.Chats(..)
        | group.CopiesToUnit(..)
        | group.MovesOut -> done
      }
    },
  )
}

/// Whether the player is between two maps, so no move can be made now.
fn between_maps(state: State) -> Bool {
  state.paused || option.is_some(state.leaving) || state.unit_ended
}

/// The move into the copy `copy` of the player's match is to be made, as `entering` says. The
/// player is owed it until the unit's facts decide it (`match_moved`): the
/// answer of a unit that is leaving its map is dropped, and the next arrival or the end of a
/// pause makes the move then. The reset is not asked here, since an ask ends the step and an
/// arrival and a resume have more to do.
fn entering_match(
  state state: State,
  copy copy: MapId,
  entering entering: finder.Entering,
) -> #(State, List(Out)) {
  let state = match_move_owed(state:, copy:, owed: Some(entering))
  case between_maps(state) {
    True -> #(state, [])
    False -> fired(state:, trigger: character_message.MatchMove(copy:))
  }
}

fn match_move_owed(
  state state: State,
  copy copy: MapId,
  owed owed: Option(finder.Entering),
) -> State {
  State(..state, group: group.owes_move(state.group, copy:, owed:))
}

/// The unit's facts for a move into a match's copy came. When the move is still owed, the copy
/// is asked to reset first if it is to be, and the move is decided once it answered; then a
/// living player goes there as Sync to Group takes one to its group's copy, and the move is
/// owed no longer.
fn match_moved(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  copy copy: MapId,
) -> #(State, List(Out)) {
  case between_maps(state), group.owed_move(state.group, copy:) {
    True, _ | False, None -> #(state, [])
    False, Some(finder.ResetFirst(started_unix_ms:)) ->
      reset_next(
        state: match_move_owed(state:, copy:, owed: Some(finder.AsItIs)),
        asker: character_ask.ByMatch(copy:, started_unix_ms:),
        worlds: [copy.world_id],
        kept: False,
      )
    False, Some(finder.AsItIs) -> {
      let state = match_move_owed(state:, copy:, owed: None)
      case facts.life.dead || state.group.stands == Some(copy) {
        True -> #(state, [])
        False -> synced_to(state:, rules:, facts:, copy:)
      }
    }
  }
}

/// This project's own choice, which no client row names: a player moved into `copy` from the
/// open world comes out where it stood, one moved on from its match's copy where it stood
/// before that, and one from any other dungeon or a plot at the entrance.
fn way_back_held(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  copy copy: MapId,
) -> State {
  let world_id = start_place.world_id(facts.place)
  let way_back = case
    dungeon.is_dungeon(tables: rules.tables, world_id:)
    || residence_map.on_a_plot(place: facts.place)
  {
    True ->
      option.to_result(state.group.stands, Nil)
      |> result.try(fn(map) { group.way_back_from(group: state.group, map:) })
      |> result.map(fn(back) { group.WayBack(..back, copy:) })
      |> option.from_result
    False -> Some(group.WayBack(copy:, place: facts.place))
  }
  State(..state, group: group.State(..state.group, way_back:))
}

/// What the guild feature reads of this character.
fn guild_player(state state: State, rules rules: Rules) -> guild.Player {
  guild.Player(
    connection: rules.connection,
    character_id: state.character_id,
    name: state.loaded.name,
    account_id: rules.account_id,
    session_epoch: state.saves.session_epoch,
    level: state.loaded.level,
    path: state.loaded.path,
    tables: rules.tables,
  )
}

/// What the custom channels feature reads of this character.
fn channel_player(
  state state: State,
  rules rules: Rules,
) -> custom_channels.Player {
  custom_channels.Player(
    connection: rules.connection,
    character_id: state.character_id,
    name: state.loaded.name,
  )
}

/// The custom channels feature's new state and what it decided, as outs in the order made.
fn channels_decided(
  state state: State,
  decided decided: #(custom_channels.State, List(custom_channels.Effect)),
) -> #(State, List(Out)) {
  let #(channels, effects) = decided
  in_order(
    state: State(..state, channels:),
    parts: list.map(effects, fn(effect) {
      case effect {
        custom_channels.Log(level:, text:) -> AsLine(level:, text:)
        custom_channels.Send(frame:) -> AsFrame(frame:)
        custom_channels.Shell(effect:) -> AsCarried(Channelled(effect:))
      }
    }),
  )
}

/// The unit is copied the guild its nameplate shows.
fn guild_shown(
  state state: State,
  nameplate nameplate: Option(copy.Nameplate),
) -> #(State, Out) {
  let #(state, out, _) =
    copy_sent(state:, change: GuildChanged(nameplate:), before: [])
  #(state, out)
}

/// What the guild feature decides of a client's request, which a leaving player's is dropped
/// without.
fn guild_asked(
  state state: State,
  asked asked: fn() -> #(guild.State, List(guild.Effect)),
) -> #(State, List(Out)) {
  case state.leaving {
    Some(_) -> dropped(state:, what: "a guild request of a leaving player")
    None -> guild_decided(state:, decided: asked())
  }
}

/// The guild feature's new state and what it decided, as outs in the order made.
fn guild_decided(
  state state: State,
  decided decided: #(guild.State, List(guild.Effect)),
) -> #(State, List(Out)) {
  let #(state, parts) = guild_parts(state:, decided:)
  in_order(state:, parts:)
}

/// The guild feature's new state and what each thing it decided is to the character. A
/// nameplate's copy is counted in the state, so it is made here.
fn guild_parts(
  state state: State,
  decided decided: #(guild.State, List(guild.Effect)),
) -> #(State, List(Sorted(Out))) {
  let #(guild, effects) = decided
  list.map_fold(effects, State(..state, guild:), fn(state, effect) {
    case effect {
      guild.Log(level:, text:) -> #(state, AsLine(level:, text:))
      guild.Send(frame:) -> #(state, AsFrame(frame:))
      guild.Shell(effect:) -> #(state, AsCarried(Guilded(effect:)))
      // Read by the step that took the delivery, which asks the store.
      guild.Mailed -> #(state, AsNothing)
      guild.Shows(guild: shown) -> {
        let #(state, out) = guild_shown(state:, nameplate: shown)
        #(state, AsCarried(out))
      }
    }
  })
}

/// The client's 0x0481: a refusal is answered at once, an accepted founding asks the store, and
/// the intent stays unsettled until the answer.
fn guild_registered(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  register register: guild_register.GuildRegister,
) -> #(State, List(Out)) {
  let founder =
    founding.Founder(
      registrar: interaction.registrar_held(
        window: state.window,
        unit_id: register.unit_id,
        player: standing_of(state:, place: facts.place),
        facts:,
        tables: rules.tables,
      ),
      level: state.loaded.level,
      member: option.is_some(state.guild.guild),
      credits: currency.credits(currencies: state.currencies),
    )
  case founding.checked(tables: rules.tables, request: register, founder:) {
    Error(result) -> founding_refused(state:, seq:, result:)
    Ok(founding) ->
      asks_store(
        state:,
        request: store.Guilds(store.FoundGuild(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          name: founding.name,
          ranks: founding.ranks,
          currency_type_id: currency.credits_type,
          held: founder.credits,
          cost: founding.cost,
        )),
        kind: character_ask.FoundingGuild(
          founding:,
          held: founder.credits,
          seq:,
        ),
      )
  }
}

/// A founding refused with `result`, which is about no guild yet.
fn founding_refused(
  state state: State,
  seq seq: Int,
  result result: guild_result.GuildResult,
) -> #(State, List(Out)) {
  guild_refused(state:, seq:, guild_id: 0, result:)
}

/// A founding or a bank move refused with `result`, about the guild `guild_id` (0 for a
/// founding): the client is told, and the intent is settled.
fn guild_refused(
  state state: State,
  seq seq: Int,
  guild_id guild_id: Int,
  result result: guild_result.GuildResult,
) -> #(State, List(Out)) {
  guild_settled(state:, seq:, decided: #(
    state.guild,
    guild.refused(state: state.guild, guild_id:, result:),
  ))
}

/// The client's intent `seq` settled with what the guild feature decided of it.
fn guild_settled(
  state state: State,
  seq seq: Int,
  decided decided: #(guild.State, List(guild.Effect)),
) -> #(State, List(Out)) {
  let #(state, parts) = guild_parts(state:, decided:)
  let #(logs, frames, carried) = sorted(effects: parts, by: fn(part) { part })
  intent_settled(
    state:,
    seq:,
    before: list.append(logs, carried),
    frames:,
    told: quiet,
    copied: [],
  )
}

/// The store's answer to a founding: the guild is taken as the character's, its credits are the
/// price less, or the client is told why nothing was founded.
fn guild_founded(
  state state: State,
  rules rules: Rules,
  now now: Now,
  founding founding: founding.Founding,
  held held: Int,
  seq seq: Int,
  answer answer: store.GuildsAnswer,
) -> #(State, List(Out)) {
  let named = "the founding of the guild " <> founding.name
  case answer {
    store.GuildFounded(guild_id:) -> {
      let total = held - founding.cost
      let now_unix_ms = step.unix_milliseconds(now:)
      let state =
        State(
          ..state,
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id: currency.credits_type,
            total:,
          ),
        )
      let guild =
        store.GuildStanding(
          guild_id:,
          name: founding.name,
          message_of_the_day: "",
          info_message: "",
          created_ms: now_unix_ms,
          ranks: founding.ranks,
          member_count: 1,
          bank_money: 0,
          bank_use: store.no_bank_use,
          influence: 0,
          bonus_used: 0,
          bank_tabs: [],
          member: store.GuildMemberRow(
            character_id: state.character_id,
            rank_index: 0,
            name: state.loaded.name,
            gender: state.loaded.gender,
            class_id: state.loaded.class_id,
            path: state.loaded.path,
            level: state.loaded.level,
            last_saved_ms: now_unix_ms,
            note: "",
          ),
        )
      let #(state, parts) =
        guild_parts(
          state:,
          decided: guild.founded(
            state: state.guild,
            player: guild_player(state:, rules:),
            guild:,
            now_unix_ms:,
          ),
        )
      let #(logs, frames, carried) =
        sorted(effects: parts, by: fn(part) { part })
      intent_settled(
        state:,
        seq:,
        before: list.append(logs, carried),
        frames: list.append(frames, [
          currency.changed_frame(
            currency_type_id: currency.credits_type,
            total:,
          ),
        ]),
        told: quiet,
        copied: [],
      )
    }
    store.FounderInGuild ->
      founding_refused(state:, seq:, result: guild_result.AtMaxGuildCount)
    store.GuildNameHeld ->
      founding_refused(state:, seq:, result: guild_result.GuildNameUnavailable)
    store.RankNamesAlike ->
      founding_refused(state:, seq:, result: guild_result.DuplicateRankName)
    store.FounderNotHeld -> {
      let #(state, outs) =
        founding_refused(state:, seq:, result: guild_result.UnableToProcess)
      #(state, [
        Log(
          level: LogWarning,
          text: named
            <> " saved nothing: a later login or a newer save holds the character, or it holds other credits",
        ),
        ..outs
      ])
    }
    store.GuildRefused(constraint:) -> {
      let #(state, outs) =
        founding_refused(state:, seq:, result: guild_result.UnableToProcess)
      #(state, [
        Log(
          level: LogError,
          text: named <> " was refused by the constraint " <> constraint,
        ),
        ..outs
      ])
    }
    store.GuildsSettled(..)
    | store.GuildRosterRead(..)
    | store.GuildMembersCounted(..)
    | store.GuildChanged(..)
    | store.GuildChangeRefused(..)
    | store.GuildBankLogRead(..)
    | store.GuildBankTabRead(..)
    | store.GuildStackNotHeld
    | store.GuildInfluenceAdded(..)
    | store.GuildPurseNotHeld
    | store.StaleWriter -> #(state, [
      Ends(level: LogError, text: named <> " was answered as another ask"),
    ])
  }
}

/// What the trade feature reads of this character beside the facts the unit read: its unit, its
/// character id, the size of its hit circle and the characters it ignores. No character of this
/// server is ever on a taxi or a vehicle: the flight purchase states that gap
/// (genesis_prime/character/flight_purchase), and a mount is not read.
fn trade_player(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
) -> trade.Player {
  trade.Player(
    connection: rules.connection,
    unit: state.unit,
    character_id: store.character_id_number(id: state.character_id),
    facts:,
    riding: False,
    hit_radius: hit_radius.of_playing(
      tables: rules.tables,
      race_id: state.loaded.race_id,
    ),
    ignored: ignored_characters(state:),
    faction_id: state.loaded.faction_id,
  )
}

/// What the trade feature reads of what the character holds.
fn trade_holdings(state state: State, rules rules: Rules) -> trade.Holdings {
  trade.Holdings(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    items: state.items,
    credits: currency.credits(currencies: state.currencies),
    tables: rules.tables,
    allowed: allowances_of(state:, rules:),
  )
}

/// The trade feature's new state and what it decided, as outs in the order made.
fn trade_decided(
  state state: State,
  decided decided: #(trade.State, List(trade.Effect)),
) -> #(State, List(Out)) {
  let #(trade, effects) = decided
  let #(logs, frames, carried) = trade_outs(effects:)
  let #(state, written) = writing(state: State(..state, trade:), frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// A delivery of the trades service, the answer to a `Ready` among them.
fn trade_delivered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  delivery delivery: trades_rule.Delivery,
) -> #(State, List(Out)) {
  trade_answered(
    state:,
    now:,
    decided: trade.delivered(
      trade: state.trade,
      unit: state.unit,
      holdings: trade_holdings(state:, rules:),
      delivery:,
      now:,
    ),
  )
}

/// A trade step after a `Ready` or a store ask, which may ask or may have moved items and
/// credits: the character holds what the step says, the unit gets the items with the step's
/// frames before them, and what the change opens is counted.
fn trade_answered(
  state state: State,
  now now: Now,
  decided decided: #(trade.State, List(trade.Effect)),
) -> #(State, List(Out)) {
  let #(trade, effects) = decided
  let #(asking, held) =
    list.fold(effects, #(state.asking, None), fn(done, effect) {
      let #(asking, held) = done
      case effect {
        trade.AskReady(..) -> #(Some(character_ask.Readying), held)
        trade.AskSwap(invite:, attempt:, swap:, ..) -> #(
          Some(character_ask.Swapping(invite:, attempt:, swap:)),
          held,
        )
        trade.Holds(items:, credits:) -> #(asking, Some(#(items, credits)))
        trade.Log(..) | trade.Send(..) | trade.Shell(..) | trade.Ends(..) ->
          done
      }
    })
  let state = State(..state, asking:)
  case held {
    None -> trade_decided(state:, decided:)
    Some(#(items, credits)) -> {
      let #(logs, frames, carried) = trade_outs(effects:)
      let held_before = state.items
      let currencies =
        currency.with_amount(
          currencies: state.currencies,
          currency_type_id: currency.credits_type,
          total: credits,
        )
      let state = State(..state, trade:, items:, currencies:)
      let #(state, copied, _) = items_copied(state:, items:, before: frames)
      let #(state, counted) =
        fired(state:, trigger: character_message.HeldChange)
      let timer = items_timer(before: held_before, after: state.items, now:)
      #(state, list.flatten([logs, carried, copied, timer, counted]))
    }
  }
}

/// The client's trade message the unit forwarded: what the feature writes is the answer the
/// link waits for.
fn trade_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: TradeAsked,
) -> #(State, List(Out)) {
  let #(trade, effects) =
    trade.asked(
      trade: state.trade,
      player: trade_player(state:, rules:, facts:),
      holdings: trade_holdings(state:, rules:),
      asked:,
      now:,
    )
  let #(logs, frames, carried) = trade_outs(effects:)
  intent_settled(
    state: State(..state, trade:),
    seq:,
    before: list.append(logs, carried),
    frames:,
    told: quiet,
    copied: [],
  )
}

/// The trade feature's effects as log lines, frames and what the connection carries out. What
/// the character holds (`Holds`) is no out.
fn trade_outs(
  effects effects: List(trade.Effect),
) -> #(List(Out), List(Frame), List(Out)) {
  sorted(effects:, by: fn(effect) {
    case effect {
      trade.Log(level:, text:) -> AsLine(level:, text:)
      trade.Send(frame:) -> AsFrame(frame:)
      trade.Shell(effect:) -> AsCarried(Traded(effect:))
      trade.AskReady(connection:, invite:, attempt:, trader:) ->
        AsCarried(AsksReady(connection:, invite:, attempt:, trader:))
      trade.AskSwap(invite:, attempt:, swap:, by_ms:) ->
        AsCarried(AskBy(
          request: store.Items(store.SwapTrade(swap:)),
          kind: character_ask.Swapping(invite:, attempt:, swap:),
          by_ms:,
        ))
      trade.Ends(level:, text:) -> AsCarried(Ends(level:, text:))
      trade.Holds(..) -> AsNothing
    }
  })
}

/// The guid of the stack held at the place, when one is.
fn guid_at(state state: State, place place: ItemPlace) -> List(Int) {
  case item_lookup.held_at(items: state.items, place:) {
    Ok(item) -> [item.item_guid]
    Error(Nil) -> []
  }
}

/// `taken` unless a stack the message names, by its guid or its place, is offered in the open
/// trade: the client starts no change of such a stack (`0x1403ad100`, `0x1403c1360`), so the
/// server refuses it as busy.
fn unless_offered(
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
fn busy_frame(guid: Int) -> Frame {
  inventory.failed(guid:, code: inventory.player_busy)
}

/// The characters this one ignores.
fn ignored_characters(state state: State) -> List(Int) {
  friendship.others(held: state.friendships, such_as: friendship.is_ignored)
}

/// The chat's new state and what it decided, as outs in the order made: a write is the
/// character's own frame, a line for the map goes to the unit, a command is the last out for the
/// host to run, and the rest is the chat's effects for the host to carry out. While a level is
/// unapplied the whole decision is held (`barrier.own_decision`) and decided when it is
/// applied, except a decision that runs a command, which is decided now with its frames held:
/// the host's step of an `Applied` takes no command and no ask.
fn chat_decided(
  state state: State,
  chat chat: chat.Chat,
  effects effects: List(chat.Effect),
) -> #(State, List(Out)) {
  let state = State(..state, chat:)
  case barrier.own_decision(barrier: state.barrier, effects:) {
    #(barrier, []) -> #(State(..state, barrier:), [])
    #(_, [_, ..]) -> chat_decided_now(state:, effects:)
  }
}

/// What the barrier let go, with the chat decisions it held decided now, after the frames and the
/// `Settled`, in the order the client made them.
fn released_with_chat(
  state state: State,
  release release: Release,
) -> #(State, List(Out)) {
  let #(barrier, decisions) = barrier.decisions_released(barrier: state.barrier)
  list.fold(
    decisions,
    #(State(..state, barrier:), released(release:)),
    fn(so_far, effects) {
      let #(state, outs) = so_far
      let #(state, decided) = chat_decided_now(state:, effects:)
      #(state, list.append(outs, decided))
    },
  )
}

/// A chat decision carried out now: see `chat_decided`.
fn chat_decided_now(
  state state: State,
  effects effects: List(chat.Effect),
) -> #(State, List(Out)) {
  let #(barrier, outs) =
    list.fold(effects, #(state.barrier, []), fn(so_far, effect) {
      let #(barrier, outs) = so_far
      case effect {
        chat.Send(frame:) -> {
          let #(barrier, now) = barrier.own_frames(barrier:, frames: [frame])
          case now {
            [] -> #(barrier, outs)
            frames -> #(barrier, [ToLink(link_message.Frames(frames:)), ..outs])
          }
        }
        chat.TellSay(said:) -> #(barrier, [
          tells_map(state:, told: map_message.Say(from: state.unit, said:)),
          ..outs
        ])
        chat.RunCommand(command:) -> #(barrier, [RunCommand(command:), ..outs])
        chat.Tell(..)
        | chat.TellWatched(..)
        | chat.UnknownZone(..)
        | chat.Watch(..)
        | chat.Unwatch(..)
        | chat.JoinGroup(..)
        | chat.LeaveGroup(..)
        | chat.Unhandled(..)
        | chat.SaysToParty(..)
        | chat.SaysToGuild(..)
        | chat.SaysToCustom(..) -> #(barrier, [Chatted(effect:), ..outs])
      }
    })
  let state = State(..state, barrier:)
  case outs {
    [RunCommand(command: dev_command.Summon(creature2_id:, level:)), ..before] -> {
      let kind = character_ask.Summoning(creature2_id:, level:)
      #(
        State(..state, asking: Some(kind)),
        list.append(list.reverse(before), [
          AskMap(
            message: map_message.Summon(
              unit: state.unit,
              creature_id: creature2_id,
              level:,
            ),
            kind:,
          ),
        ]),
      )
    }
    _ -> #(state, list.reverse(outs))
  }
}

/// What the connection does with a tell when it holds no player in the world: a whisper is
/// answered `NotHeard`, any other tell is dropped. A player who hides from a whisper's sender
/// answers it the same way, so that the sender cannot tell the two apart.
pub fn without_player(tell tell: chat_tell.Tell) -> List(Out) {
  case tell {
    chat_tell.Whisper(whisper:, from:, ..) -> [
      Chatted(effect: chat.Tell(
        to: step.Connection(from),
        tell: chat_tell.NotHeard(whisper:),
      )),
    ]
    chat_tell.ZoneLine(..)
    | chat_tell.RealmLine(..)
    | chat_tell.GuildLine(..)
    | chat_tell.Heard(..)
    | chat_tell.MailWaiting
    | chat_tell.OrderFilled(..)
    | chat_tell.Auctioned(..)
    | chat_tell.NotHeard(..) -> []
  }
}

/// What a connection with no player answers a group tell: an invite or a join request is
/// `NotDelivered`, so its sender is told no player holds the name, and a reply is dropped.
pub fn group_without_player(tell tell: group_tell.Tell) -> List(Out) {
  case tell {
    group_tell.Invite(from:, watch:, inviter: sender, ..)
    | group_tell.JoinRequest(from:, watch:, requester: sender, ..) -> [
      Grouped(group.TellConnection(
        to: from,
        tell: group_tell.NotDelivered(watch:, sender: sender.identity),
      )),
    ]
    group_tell.NotDelivered(..) -> []
  }
}

/// What the connection does with a guild tell when it holds no player in the world: an invite
/// is refused, a reply is dropped.
pub fn guild_without_player(tell tell: guild_tell.Tell) -> List(Out) {
  guild_invite.without_player(tell:)
  |> list.map(fn(effect) { Guilded(effect: guild.Inviting(effect:)) })
}

/// What the connection does with a friend tell when it holds no player in the world: an invite is
/// answered `Refused` (the invitee is not in the world), a reply is dropped.
pub fn friend_without_player(tell tell: friend_tell.Tell) -> List(Out) {
  friend_invite.offline(tell:)
  |> list.map(fn(effect) { Invited(effect:) })
}

fn dropped(state state: State, what what: String) -> #(State, List(Out)) {
  unwanted(
    state:,
    text: what
      <> " was dropped: it is not from the unit the character is attached to",
  )
}

/// What the barrier let go, as messages for the link: the frames, then the `Settled`.
fn released(release release: Release) -> List(Out) {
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
      bars_saved(state:, rules:, seq:, save:, facts:)
    intent_character.Interaction(asked:) ->
      talked(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.Quest(asked:) ->
      quest_asked(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.QuestTurnedIn(turn_in:) ->
      turn_in_asked(state:, rules:, now:, seq:, facts:, message: turn_in)
    intent_character.Inventory(asked:) ->
      moved(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.SatchelMove(asked:) ->
      satchel_moved(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.Purchase(buy:) ->
      bought(state:, rules:, now:, seq:, facts:, buy:)
    intent_character.LootTake(take:) ->
      loot_take_asked(state:, rules:, seq:, facts:, take:)
    intent_character.LootVacuum ->
      loot_vacuum_asked(state:, rules:, seq:, facts:)
    intent_character.BuyBack(back:) ->
      bought_back(state:, rules:, now:, seq:, facts:, back:)
    intent_character.Sale(asked:) ->
      sold(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.TradeskillLearn(learn:, replaced:) ->
      tradeskill_taken(state:, rules:, seq:, facts:, learn:, replaced:)
    intent_character.GridCraft(asked:) ->
      grid_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.Talent(asked:) ->
      talent_asked(state:, rules:, seq:, asked:)
    intent_character.Chat(..) ->
      panic as "the chat is the character's own and is not forwarded by the unit"
    intent_character.Info(..) ->
      panic as "the info request is the character's own and is not forwarded by the unit"
    intent_character.Friendship(..) ->
      panic as "the friendship request is the character's own and is not forwarded by the unit"
    intent_character.FriendWindow(asked:) ->
      friend_window_asked(state:, rules:, seq:, asked:)
    intent_character.Group(..) ->
      panic as "the group request is the character's own and is not forwarded by the unit"
    intent_character.GuildOperation(..) | intent_character.GuildBankTab(..) ->
      panic as "the guild request is the character's own and is not forwarded by the unit"
    intent_character.Channel(..) ->
      panic as "the channel request is the character's own and is not forwarded by the unit"
    intent_character.GuildRegister(register:) ->
      guild_registered(state:, rules:, seq:, facts:, register:)
    intent_character.Instance(asked:) ->
      instance_taken(state:, rules:, seq:, facts:, asked:)
    intent_character.Finder(asked:) ->
      finder_taken(state:, rules:, seq:, facts:, asked:)
    intent_character.GuildInviteResponse(..) ->
      panic as "the guild invite answer is the character's own and is not forwarded by the unit"
    intent_character.Mail(asked:) ->
      mail_asked(state:, rules:, seq:, facts:, asked:)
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
      amp_reset_asked(state:, rules:, now:, seq:, facts:, request:)
    intent_character.ActionSetSwitched(request:) ->
      set_switched(state:, rules:, seq:, request:, facts:)
    intent_character.ChairSit(request:) ->
      chair_sit_asked(state:, rules:, seq:, facts:, request:)
    intent_character.PathUnlock(request:) ->
      path_unlock_asked(state:, rules:, seq:, facts:, path: request.path)
    intent_character.PathChange(request:) ->
      path_change_asked(state:, rules:, now:, seq:, facts:, request:)
    intent_character.PathPlace(request:) ->
      path_place_claimed(state:, rules:, seq:, facts:, request:)
    intent_character.AccountItemTake(request:) ->
      account_item_take_requested(
        state:,
        rules:,
        now:,
        seq:,
        facts:,
        entry_id: request.entry_id,
      )
    intent_character.Trade(asked:) ->
      trade_asked(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.Market(asked:) ->
      market_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.Auction(asked:) ->
      auction_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.ItemStore(asked:) ->
      item_store_asked(state:, rules:, now:, seq:, asked:)
    intent_character.Decor(asked:) ->
      decor_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.Repair(asked: repair_asked.VendorRepair(message:)) ->
      repair_taken(state:, rules:, seq:, facts:, repair: message)
    intent_character.Conversion(asked: conversion_asked.ResourceConvert(
      message:,
    )) -> conversion_taken(state:, rules:, now:, seq:, facts:, request: message)
    intent_character.HousingPlug(asked:) ->
      plug_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.HousingVisit(asked:) ->
      visit_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.RuneSlots(asked:) ->
      case rune_edit.received(asked:) {
        rune_edit.Fill(message:) ->
          rune_fill_requested(state:, rules:, facts:, seq:, message:)
        rune_edit.Shape(asked:) ->
          rune_slot_asked(state:, rules:, facts:, seq:, asked:)
      }
    intent_character.GuildBank(asked: guild_bank_asked.GuildBankMoneyRequest(
      message:,
    )) -> bank_money_asked(state:, rules:, seq:, facts:, message:)
    intent_character.GuildBank(asked: guild_bank_asked.GuildBankTabOpen(
      message:,
    )) -> bank_tab_asked(state:, rules:, now:, seq:, facts:, message:)
    intent_character.GuildBank(asked: guild_bank_asked.GuildBankItemMove(
      message:,
    )) ->
      bank_item_asked(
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
      bank_item_asked(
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

/// Carries out `at` with the guild a client's request at its banker names, refused unless it is
/// the character's own of this realm, in a view that holds, and the banker's window is held.
fn at_the_guild_banker(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  at at: fn(store.GuildId) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  let refused = fn(result) { guild_refused(state:, seq:, guild_id:, result:) }
  let at_the_banker = fn() {
    interaction.guild_banker_held(
      window: state.window,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
    )
  }
  case guild.bank_asked(state: state.guild, realm_id:, guild_id:) {
    Error(result) -> refused(result)
    Ok(guild) ->
      case at_the_banker() {
        False -> refused(guild_result.BankerOutOfRange)
        True -> at(guild)
      }
  }
}

/// The client opened a tab of its guild's bank that it has not loaded (0x0477).
fn bank_tab_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  message message: GuildBankTabOpen,
) -> #(State, List(Out)) {
  use _ <- at_the_guild_banker(
    state:,
    rules:,
    seq:,
    facts:,
    realm_id: message.realm_id,
    guild_id: message.guild_id,
  )
  guild_settled(
    state:,
    seq:,
    decided: guild.tab_opened(
      state: state.guild,
      player: guild_player(state:, rules:),
      location: message.location,
      now_ms: now.monotonic_ms,
    ),
  )
}

/// The client's item move with its guild's bank (0x0473, 0x0471): one `judged` refuses is
/// answered at once, and one that passes asks the guilds service, with the intent unsettled
/// until its answer.
fn bank_item_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  judged judged: fn(guild_items.Holds) ->
    Result(guild_items.Asked, guild_result.GuildResult),
) -> #(State, List(Out)) {
  use guild <- at_the_guild_banker(
    state:,
    rules:,
    seq:,
    facts:,
    realm_id:,
    guild_id:,
  )
  let holds =
    guild_items.Holds(
      tables: rules.tables,
      items: state.items,
      loaded: state.guild.loaded,
      tabs: guild.tab_count(state: state.guild),
      allowed: allowances_of(state:, rules:),
      offered: trade.offered(trade: state.trade, items: state.items),
      now_unix_ms: step.unix_milliseconds(now:),
    )
  case judged(holds) {
    Error(result) -> guild_refused(state:, seq:, guild_id:, result:)
    Ok(guild_items.Asked(move:, limits:, notes:)) -> {
      let asks =
        AsksGuildItem(
          connection: rules.connection,
          guild:,
          move:,
          limits:,
          account_id: rules.account_id,
          session_epoch: state.saves.session_epoch,
        )
      let asking = Some(character_ask.BankingGuild(guild:, seq:, facts:))
      #(
        State(..state, asking:),
        list.append(list.map(notes, Log(level: LogInfo, text: _)), [asks]),
      )
    }
  }
}

/// An item moved: the client is told what its bags became. The tabs' changes reach it as
/// they reach every member, by the service's news and in the service's order; the client
/// keeps a bank's items with the guild and apart from its bags (`0x14057d190`,
/// `0x14057d370`), so the two need no order between them.
fn bank_items_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  bag bag: List(store.BagChange),
) -> #(State, List(Out)) {
  let now_unix_ms = step.unix_milliseconds(now:)
  let #(items, frames) =
    list.map_fold(bag, state.items, fn(items, change) {
      bag_changed(rules, now_unix_ms, items, change)
    })
  let held_before = state.items
  items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs: [],
      frames:,
      items:,
      currencies: state.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(after) { items_timer(before: held_before, after:, now:) },
    ),
  )
}

/// What one change of the bags leaves of the held items, and the frame that tells it.
fn bag_changed(
  rules: Rules,
  now_unix_ms: Int,
  items: List(HeldItem),
  change: store.BagChange,
) -> #(List(HeldItem), Frame) {
  let reason = item_frame.guild_bank
  case change {
    store.BagGone(item_guid:) -> #(
      inventory.without(items:, guid: item_guid),
      item_frame.item_removed_frame(guid: item_guid, reason:),
    )
    store.BagCounted(item_guid:, count:) -> #(
      inventory.restacked(items:, guid: item_guid, count:),
      item_frame.count_changed_frame(guid: item_guid, count:, reason:),
    )
    store.BagGot(item:) -> #(
      list.append(items, [item]),
      item_frame.held_item_frame(
        tables: rules.tables,
        item:,
        now_unix_ms:,
        reason:,
      ),
    )
  }
}

/// The client's money move with its guild's bank (0x04A8): a refusal is answered at once, and
/// a move made at the held banker's window asks the guilds service, with the intent unsettled
/// until its answer.
fn bank_money_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  message message: GuildBankMoneyRequest,
) -> #(State, List(Out)) {
  use guild <- at_the_guild_banker(
    state:,
    rules:,
    seq:,
    facts:,
    realm_id: message.realm_id,
    guild_id: message.guild_id,
  )
  #(
    State(
      ..state,
      asking: Some(character_ask.BankingGuild(guild:, seq:, facts:)),
    ),
    [
      AsksGuildBank(
        connection: rules.connection,
        guild:,
        amount: guild_bank.amount(written: message.amount),
        held: currency.credits(currencies: state.currencies),
        cap: currency.credits_cap(tables: rules.tables),
        account_id: rules.account_id,
        session_epoch: state.saves.session_epoch,
      ),
    ],
  )
}

/// The guilds service's answer to a money move: the purse as the store holds it (0x0919), or
/// why nothing moved. The bank's money (0x048D) and what the character has taken today
/// (0x04A1) follow as the service's deliveries.
fn bank_money_answered(
  state state: State,
  guild guild: store.GuildId,
  seq seq: Int,
  answer answer: Result(Int, guild_result.GuildResult),
) -> #(State, List(Out)) {
  case answer {
    Error(result) -> {
      let store.GuildId(guild_id) = guild
      guild_refused(state:, seq:, guild_id:, result:)
    }
    Ok(total) -> {
      let currencies =
        currency.with_amount(
          currencies: state.currencies,
          currency_type_id: currency.credits_type,
          total:,
        )
      intent_settled(
        state: State(..state, currencies:),
        seq:,
        before: [],
        frames: [
          currency.changed_frame(
            currency_type_id: currency.credits_type,
            total:,
          ),
        ],
        told: quiet,
        copied: [],
      )
    }
  }
}

/// The client's store request (`item_store.asked`): the catalog and a refusal are answered at
/// once, within the limit the state keeps; a purchase that passes and the history ask the store,
/// and the intent stays unsettled until the answer.
fn item_store_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  asked asked: ItemStoreAsked,
) -> #(State, List(Out)) {
  let #(store_requests, next) =
    item_store.asked(
      asked:,
      catalog: rules.store_catalog,
      requests: state.store_requests,
      buyer: item_store.Buyer(
        tables: rules.tables,
        realm_id: rules.realm_id,
        character_id: store.character_id_number(id: state.character_id),
        held: state.account_items,
        generic_unlocks: state.generic_unlocks,
        counts: entitlement_counts(state:, rules:),
      ),
      now:,
    )
  let state = State(..state, store_requests:)
  case next {
    item_store.Answer(effects:) -> {
      let #(logs, frames, _) =
        sorted(effects:, by: fn(effect) {
          case effect {
            item_store.Log(level:, text:) -> AsLine(level:, text:)
            item_store.Send(frame:) -> AsFrame(frame:)
          }
        })
      intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    }
    item_store.Buy(purchase:) ->
      asks_store(
        state:,
        request: store.AccountItems(store.BuyOffer(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          offer_id: purchase.offer_id,
          offer_name: purchase.offer_name,
          account_currency_type_id: purchase.account_currency_type_id,
          price: purchase.price,
          account_item_ids: purchase.account_item_ids,
        )),
        kind: character_ask.BuyingOffer(
          seq:,
          account_currency_type_id: purchase.account_currency_type_id,
        ),
      )
    item_store.ReadPurchases ->
      asks_store(
        state:,
        request: store.AccountItems(store.ListPurchases(
          account_id: rules.account_id,
        )),
        kind: character_ask.ListingPurchases(seq:),
      )
  }
}

/// The store answered a purchase. Bought: the new entries join the inventory and are told as
/// any new entry is, then the paid currency's total by 0x966, which tells it even when the
/// client already shows that number, then the result. Too dear: the true total and the
/// refusal. A purchase the store did not save ends the connection, the state kept.
fn offer_bought_answered(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  account_currency_type_id account_currency_type_id: Int,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  let paid = fn(state: State) {
    account_currency_frame.list_frame(totals: [
      store.HeldAccountCurrency(
        account_currency_type_id:,
        amount: account_currency.held(
          account_currencies: state.account_currencies,
          account_currency_type_id:,
        ),
      ),
    ])
  }
  let ends = fn(level, why) {
    #(state, [Ends(level:, text: "a purchase of a store offer" <> why)])
  }
  case answer {
    store.OfferBought(entries:, account_currencies:) -> {
      let #(state, added) =
        account_items_added(state:, rules:, added: entries, account_currencies:)
      intent_settled(
        state:,
        seq:,
        before: [],
        frames: list.append(added, [
          paid(state),
          item_store.bought_frame(),
        ]),
        told: quiet,
        copied: [],
      )
    }
    store.OfferTooDear(account_currencies:) -> {
      let state =
        State(
          ..state,
          account_currencies: account_currency.saved(
            account_currencies: state.account_currencies,
            totals: account_currencies,
          ),
        )
      intent_settled(
        state:,
        seq:,
        before: [
          Log(
            level: LogWarning,
            text: "a purchase of a store offer: the account holds less than the price",
          ),
        ],
        frames: [
          paid(state),
          purchase_refusal.frame(),
        ],
        told: quiet,
        copied: [],
      )
    }
    store.AccountItemNotSaved ->
      ends(LogWarning, ": a later login holds the character")
    store.AccountItemSaveRefused(constraint:) ->
      ends(
        LogError,
        ": the store refused the change by the constraint " <> constraint,
      )
    store.AccountItemTaken(..)
    | store.AccountItemGone(..)
    | store.AccountItemOverCap(..)
    | store.AccountItemAdded(..)
    | store.PurchasesListed(..) ->
      panic as "a purchase is answered with what it bought or why not"
  }
}

/// The store answered the history: it is told as it came, the newest first.
fn purchases_listed(
  state state: State,
  seq seq: Int,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.PurchasesListed(purchases:) ->
      intent_settled(
        state:,
        seq:,
        before: [],
        frames: [item_store.history_frame(purchases:)],
        told: quiet,
        copied: [],
      )
    store.AccountItemTaken(..)
    | store.AccountItemGone(..)
    | store.AccountItemOverCap(..)
    | store.AccountItemNotSaved
    | store.AccountItemSaveRefused(..)
    | store.AccountItemAdded(..)
    | store.OfferBought(..)
    | store.OfferTooDear(..) ->
      panic as "the purchase history is answered with the purchases"
  }
}

/// What the client asks of the house plot's plug and its house: the plug list, a press of one
/// of the house's doors (`house_door`), or a change judged against the character as it is now
/// (`house`). An accepted change is saved before the client is told.
fn plug_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: HousingPlugAsked,
) -> #(State, List(Out)) {
  let told = fn(frames) {
    intent_settled(state:, seq:, before: [], frames:, told: quiet, copied: [])
  }
  case asked {
    housing_plug_asked.HousingVendorListRequest(message) ->
      told([house.list_frame(tables: rules.tables, kind: message.kind)])
    housing_plug_asked.HousingDoorUse(message) -> {
      let pressed =
        house_door.press(
          tables: rules.tables,
          held: visit.stood_on(visit: state.visiting, own: state.residence),
          realm_id: rules.realm_id,
          asked: message,
          standing: decor_prop.doors(held: state.props),
          place: facts.place,
          race_id: state.loaded.race_id,
          dead: facts.life.dead,
        )
      let out = case pressed {
        Ok(place) -> ToUnit(unit_message.Place(from: state.address, place:))
        Error(refusal) ->
          Log(
            level: LogWarning,
            text: "a house door's press was refused: "
              <> house_door.why(refusal:),
          )
      }
      intent_settled(
        state:,
        seq:,
        before: [out],
        frames: [],
        told: quiet,
        copied: [],
      )
    }
    housing_plug_asked.HousingPlugUpdate(message) -> {
      let judged =
        house.judge(
          tables: rules.tables,
          at: decor_at(state:, rules:, place: facts.place),
          asked: message,
          place: facts.place,
        )
      case judged {
        Error(code) -> told([decor.result_frame(code:)])
        Ok(house.Replacement(residence:, plug:, change:)) ->
          asks_store(
            state:,
            request: store.Decor(store.SaveHousePlug(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              residence_id: residence.residence_id,
              plot_index: house.house_plot_index,
              known: store.house_plug(residence:),
              plug:,
              changed: change.changed,
              currencies: change.currencies,
            )),
            kind: character_ask.Decorating(save: decor.SavingPlug(
              plug:,
              change:,
              facts:,
              seq:,
            )),
          )
      }
    }
  }
}

/// A press of a visit or of the way home (`visit.judge`): the store is asked whose home a name
/// or an identity is, or the player goes home, or is told why not.
fn visit_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: HousingVisitAsked,
) -> #(State, List(Out)) {
  case visit.judge(asked:, visitor: visitor_of(state:, rules:, facts:)) {
    visit.Searches(by:, name:) ->
      asks_store(
        state:,
        request: store.Homes(store.FindHome(by:, reader: state.character_id)),
        kind: character_ask.FindingHome(by:, name:, seq:, facts:),
      )
    visit.Saves(level:) ->
      asks_store(
        state:,
        request: store.Residence(store.SetPrivacy(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          level:,
        )),
        kind: character_ask.SavingPrivacy(level:, seq:),
      )
    visit.Lists ->
      asks_store(
        state:,
        request: store.Homes(store.ListOpenHomes(
          asker: state.character_id,
          most: privacy.most_listed,
          points: privacy.sample_points,
        )),
        kind: character_ask.ListingHomes(seq:),
      )
    visit.Unsaved(why:) ->
      answered_intent(
        state:,
        seq:,
        logged: [Log(level: LogInfo, text: why)],
        frames: basics(state:),
      )
    visit.Refused(..) as judged
    | visit.GoesHome as judged
    | visit.Stays(..) as judged
    | visit.Joins(..) as judged ->
      home_judged(state:, rules:, seq:, facts:, judged:)
  }
}

/// An intent answered with these frames, with nobody moved.
fn answered_intent(
  state state: State,
  seq seq: Int,
  logged logged: List(Out),
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  intent_settled(state:, seq:, before: logged, frames:, told: quiet, copied: [])
}

/// The 0x010E of the character's home, none for a character with no home.
fn basics(state state: State) -> List(Frame) {
  case state.residence {
    Some(held) -> [
      world_entry.housing_basics_frame(held, level: state.privacy),
    ]
    None -> []
  }
}

/// The store's answer to the save of who may enter the player's home. The client changes
/// nothing until the 0x010E that follows the save (`opcode.0x10e`).
fn privacy_saved(
  state state: State,
  level level: ResidencePrivacyLevel,
  seq seq: Int,
  answer answer: store.ResidenceAnswer,
) -> #(State, List(Out)) {
  let unsaved = fn(log_level, text) {
    let logged = [Log(level: log_level, text:)]
    answered_intent(state:, seq:, logged:, frames: [])
  }
  case answer {
    store.PrivacySaved -> {
      let state = State(..state, privacy: level)
      answered_intent(state:, seq:, logged: [], frames: basics(state:))
    }
    store.ResidenceNotHeld ->
      unsaved(
        LogWarning,
        "a later login holds the character, so no privacy level was saved",
      )
    store.ResidenceRefused(constraint:) ->
      unsaved(
        LogError,
        "a privacy level was refused by the constraint " <> constraint,
      )
    store.ResidenceSettled(..) | store.ResidenceAlreadySettled(..) ->
      panic as "a privacy save was answered as a settle"
  }
}

/// The store's answer to the ask of the random homes.
fn homes_listed(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  answer answer: Option(store.HomeAnswer),
) -> #(State, List(Out)) {
  let frames = case answer {
    Some(store.OpenHomes(homes:)) -> [
      privacy.list_frame(homes:, realm_id: rules.realm_id),
    ]
    None -> []
    Some(store.HomeFound(..))
    | Some(store.HomeRead(..))
    | Some(store.NoHome(..))
    | Some(store.NoOwner) ->
      panic as "the store answered the list of homes with another answer"
  }
  answered_intent(state:, seq:, logged: unanswered_logged(answer:), frames:)
}

/// The player as a visit is judged for it, its unit's facts beside.
fn visitor_of(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
) -> visit.Visitor {
  visit.Visitor(
    visit: state.visiting,
    residence: state.residence,
    character_id: state.character_id,
    name: state.loaded.name,
    realm_id: rules.realm_id,
    on_a_plot: residence_map.on_a_plot(place: facts.place),
    dead: facts.life.dead,
  )
}

/// The store's answer to whose home was pressed for.
fn home_found(
  state state: State,
  rules rules: Rules,
  by by: store.HomeBy,
  name name: String,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  answer answer: Option(store.HomeAnswer),
) -> #(State, List(Out)) {
  let visitor = visitor_of(state:, rules:, facts:)
  let judged = case answer {
    Some(answer) -> visit.found(answer:, by:, name:, visitor:)
    None -> visit.unanswered(visitor:)
  }
  let #(state, outs) = home_judged(state:, rules:, seq:, facts:, judged:)
  #(state, list.append(unanswered_logged(answer:), outs))
}

/// The line of a read of a home the store gave no answer to.
fn unanswered_logged(answer answer: Option(store.HomeAnswer)) -> List(Out) {
  case answer {
    Some(_) -> []
    None -> [
      Log(level: LogWarning, text: "the store gave no answer about a home"),
    ]
  }
}

/// What a press for a home comes to, the intent settled and the player moved.
fn home_judged(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  judged judged: visit.Judged,
) -> #(State, List(Out)) {
  let settled = fn(logged, frames) {
    answered_intent(state:, seq:, logged:, frames:)
  }
  let goes = fn(kind) {
    let #(state, told) = settled([], [])
    let #(state, moved) =
      to_plots(state:, rules:, health: facts.life.saved_health, kind:)
    #(state, list.append(told, moved))
  }
  case judged {
    visit.Refused(code:, name:) ->
      settled([], [decor.named_result_frame(code:, name:)])
    visit.Stays(why:) ->
      settled([Log(level: LogInfo, text: "a visit moved nobody: " <> why)], [])
    visit.GoesHome -> goes(character_message.ToHome)
    visit.Joins(home:) -> goes(character_message.ToVisit(home:))
    visit.Searches(..) | visit.Saves(..) | visit.Unsaved(..) | visit.Lists ->
      panic as "this judgement is acted on where the press is judged"
  }
}

/// The move to where one arrives on a plot.
fn to_plots(
  state state: State,
  rules rules: Rules,
  health health: Int,
  kind kind: character_message.MoveKind,
) -> #(State, List(Out)) {
  let place = skyplot_property.skyplot(tables: rules.tables).entry
  ordered_to(state:, place:, health:, kind:)
}

/// The visit's timer fired: the store is asked for what the visit needs of the home. A player
/// on its way out is not judged, and what was to be read is kept.
fn visit_due(
  state state: State,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: between_maps(state) || stay_held(state:),
    return: #(state, []),
  )
  let #(visiting, due) = visit.due(visit: state.visiting)
  let state = State(..state, visiting:)
  case due {
    Some(#(residence_id, rows)) ->
      asks_store(
        state:,
        request: store.Homes(store.ReadHome(
          residence_id:,
          reader: state.character_id,
          rows:,
        )),
        kind: character_ask.ReadingHome(rows:, facts:),
      )
    None -> #(state, [])
  }
}

/// The store's answer to a read of the visited home (`visit.read`).
fn home_read(
  state state: State,
  rules rules: Rules,
  rows rows: store.HomeRows,
  facts facts: unit_facts.Facts,
  answer answer: Option(store.HomeAnswer),
) -> #(State, List(Out)) {
  let read =
    visit.read(
      tables: rules.tables,
      visit: state.visiting,
      visitor: visitor_of(state:, rules:, facts:),
      rows:,
      answer:,
    )
  let logged = unanswered_logged(answer:)
  case read {
    visit.Kept(visit: visiting) -> #(State(..state, visiting:), logged)
    // The player goes to its own home: a visitor always holds one, since a visit starts on a
    // plot and only a home's holder comes onto one.
    visit.Unshown(code:, name:) -> {
      let refused =
        ToLink(
          link_message.Frames(frames: [decor.named_result_frame(code:, name:)]),
        )
      let #(state, moved) =
        to_plots(
          state:,
          rules:,
          health: facts.life.saved_health,
          kind: character_message.ToHome,
        )
      #(state, list.flatten([logged, [refused], moved]))
    }
    visit.Showing(visit: visiting, frames:, plug:, replaced:) -> {
      // A decor the read took away leaves the props held as standing, so a report of it placed
      // again stands it. A visitor takes no unit down, so the map is told of none.
      let held =
        decor_prop.saved(
          held: state.props,
          unit: state.unit,
          decor_after: visit.shown_decor(visit: visiting, own: state.decor),
        ).0
      // A house that is gone takes its doors with it, and a player inside is put out onto the
      // plot, a marked guess.
      let #(props, put_out) = case replaced {
        False -> #(held, [])
        True -> #(
          decor_prop.house_changed(held:, unit: state.unit).0,
          case decor.inside_at(tables: rules.tables, place: facts.place) {
            True -> [
              ToUnit(unit_message.Place(
                from: state.address,
                place: skyplot_property.skyplot(tables: rules.tables).entry,
              )),
            ]
            False -> []
          },
        )
      }
      let state = State(..state, visiting:, props:)
      let sent = case frames {
        [] -> []
        _ -> [ToLink(link_message.Frames(frames:))]
      }
      let stood = case plug {
        Some(plug) -> [
          tells_map(
            state:,
            told: map_message.StandPlugs(unit: state.unit, plugs: [plug]),
          ),
        ]
        None -> []
      }
      #(state, list.flatten([sent, stood, put_out]))
    }
  }
}

/// Whether a player at `place` is on its own plot, where its changes show and are told.
fn at_home(state state: State, place place: start_place.Place) -> Bool {
  residence_map.on_a_plot(place:) && state.visiting == visit.NotVisiting
}

/// The residence whose decor may be sent again to the client: none on another's plot, where
/// the client holds that home alone.
fn own_on_screen(state state: State) -> Option(store.HeldResidence) {
  case state.visiting {
    visit.NotVisiting -> state.residence
    visit.Entering(..) | visit.Shown(..) -> None
  }
}

/// What a saved change of the own plot tells who visits it: the decor that now stands other
/// than before, the decor that stands no more, and, for a saved plug, the house left standing.
fn plot_changed(
  unit unit: unit_address.UnitAddress,
  save save: decor.Save,
  change change: decor.Change,
  added added: List(store.HeldDecor),
) -> List(map_message.CharacterTold) {
  let stands = fn(held: store.HeldDecor) { option.is_some(held.placed) }
  let ids = fn(held: List(store.HeldDecor)) {
    list.map(held, fn(held) { held.decor_id })
  }
  let #(placed, crated) = list.partition(change.changed, stands)
  let placed = ids(list.append(list.filter(added, stands), placed))
  let gone = ids(list.append(crated, change.removed))
  let house = case save {
    decor.SavingPlug(plug:, ..) -> map_answer.HouseNow(plug_item_id: plug)
    decor.SavingChange(..) | decor.SavingItem(..) -> map_answer.SameHouse
  }
  case placed, gone, house {
    [], [], map_answer.SameHouse -> []
    _, _, map_answer.SameHouse | _, _, map_answer.HouseNow(..) -> [
      map_message.PlotChanged(
        unit:,
        change: map_answer.PlotChange(placed:, gone:, house:),
      ),
    ]
  }
}

/// What the client asks of housing decor, judged against the character as it is now (`decor`).
/// What is accepted is saved before the client is told.
fn decor_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: HousingDecorAsked,
) -> #(State, List(Out)) {
  // Built only where it is judged: the client reports each prop and door it loads (0x04E6),
  // which judges nothing.
  let at = fn() { decor_at(state:, rules:, place: facts.place) }
  let told = fn(frames) {
    intent_settled(state:, seq:, before: [], frames:, told: quiet, copied: [])
  }
  let saved = fn(request, save) {
    asks_store(
      state:,
      request: store.Decor(request),
      kind: character_ask.Decorating(save:),
    )
  }
  let save_change = fn(
    change: decor.Change,
    refusals,
    residence: store.HeldResidence,
  ) {
    saved(
      store.SaveDecor(
        account_id: rules.account_id,
        character_id: state.character_id,
        session_epoch: state.saves.session_epoch,
        residence_id: residence.residence_id,
        added: change.added,
        changed: change.changed,
        removed: list.map(change.removed, fn(held) { held.decor_id }),
        currencies: change.currencies,
        account_currencies: change.account_currencies,
      ),
      decor.SavingChange(change:, refusals:, facts:, seq:),
    )
  }
  case asked {
    housing_decor_asked.HousingDecorUpdate(message:) -> {
      let judged =
        decor.judge(
          tables: rules.tables,
          at: at(),
          operation: message.operation,
          entries: message.entries,
          pay_with_tokens: message.pay_with_tokens,
        )
      case judged.change, state.residence {
        // A change is accepted only with a residence.
        Some(change), Some(residence) ->
          save_change(change, judged.refusals, residence)
        _, _ ->
          told(decor.refusal_frames(
            realm_id: rules.realm_id,
            residence: own_on_screen(state:),
            decor: state.decor,
            refusals: judged.refusals,
          ))
      }
    }
    housing_decor_asked.HousingDecorCrateAll(message:) ->
      case
        decor.crate_all(
          at: at(),
          residence_realm: message.residence_realm,
          residence_id: message.residence_id,
        ),
        state.residence
      {
        Ok(Some(change)), Some(residence) -> save_change(change, [], residence)
        Ok(_), _ -> told([])
        Error(code), _ -> told([decor.result_frame(code:)])
      }
    // The client changes its own mode and waits for no answer (`opcode.0x53c`).
    housing_decor_asked.HousingEditMode(message:) -> {
      let logs = case
        decor.own_residence(
          held: state.residence,
          realm_id: rules.realm_id,
          residence_realm: message.residence_realm,
          residence_id: message.residence_id,
        )
      {
        Ok(_) -> []
        Error(code) -> [
          Log(
            level: LogDebug,
            text: "edit mode of a residence the player does not hold, result "
              <> int.to_string(code),
          ),
        ]
      }
      intent_settled(
        state:,
        seq:,
        before: logs,
        frames: [],
        told: quiet,
        copied: [],
      )
    }
    // The client reports by itself where a prop or a door stands (`opcode.0x4e6`).
    housing_decor_asked.HousingDecorPropReport(message) -> {
      let #(props, asks, line) =
        decor_prop.reported(
          tables: rules.tables,
          held: state.props,
          report: message,
          unit: state.unit,
          realm_id: rules.realm_id,
          residence: visit.stood_on(visit: state.visiting, own: state.residence),
          decor: visit.shown_decor(visit: state.visiting, own: state.decor),
          visiting: state.visiting != visit.NotVisiting,
        )
      intent_settled(
        state: State(..state, props:),
        seq:,
        before: list.append(
          option.values([option.map(line, Log(level: LogInfo, text: _))]),
          list.map(asks, tells_map(state:, told: _)),
        ),
        frames: [],
        told: quiet,
        copied: [],
      )
    }
    housing_decor_asked.HousingDecorItemUse(message:) ->
      case
        state.residence,
        item_lookup.held_with_guid(items: state.items, guid: message.item_guid)
      {
        None, _ -> told([decor.result_frame(code: decor.no_home)])
        Some(_), None -> told([decor.result_frame(code: decor.not_sold)])
        Some(residence), Some(item) -> {
          use <- unless_offered(
            state:,
            guids: [item.item_guid],
            refused: fn(guid) { told([busy_frame(guid)]) },
          )
          case decor.crate_item(tables: rules.tables, at: at(), item:) {
            Error(code) -> told([decor.result_frame(code:)])
            Ok(#(spend, new)) ->
              saved(
                store.CrateDecorItem(
                  account_id: rules.account_id,
                  character_id: state.character_id,
                  session_epoch: state.saves.session_epoch,
                  residence_id: residence.residence_id,
                  item:,
                  stack_count: case spend {
                    item_charge.StackLowered(stack_count:) -> Some(stack_count)
                    item_charge.Gone
                    | item_charge.ChargeLowered(..)
                    | item_charge.NothingToSpend -> None
                  },
                  decor: new,
                ),
                decor.SavingItem(item:, spend:, facts:, seq:),
              )
          }
        }
      }
  }
}

fn decor_at(
  state state: State,
  rules rules: Rules,
  place place: start_place.Place,
) -> decor.At {
  let reward_decor =
    reward_property.owned_decor_reward(
      tables: rules.tables,
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
    )
  decor.At(
    residence: state.residence,
    realm_id: rules.realm_id,
    on_plot: at_home(state:, place:),
    decor: state.decor,
    currencies: state.currencies,
    account_currencies: state.account_currencies,
    owned_limit: decor.owned_limit(tables: rules.tables, reward_decor:),
    placed_limits: decor.placed_limits(tables: rules.tables, reward_decor:),
    wearer: wearer_of(state:, rules:, place:),
    quests: quest_log.view(log: state.quests),
  )
}

/// The store's answer to a change of decor, the use of a decor item or a change of the house
/// plot's plug. A save stored is the character's from here: the client hears of the money or the
/// item, then of its decor when it is on its plot, then of a new plug's house and plots, then of
/// the entries of the message that were refused, and the map is told the new building. A save the
/// store did not make changes nothing and answers HousingResult 1, for a plug 35.
fn decor_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  save save: decor.Save,
  answer answer: store.DecorAnswer,
) -> #(State, List(Out)) {
  let #(facts, seq) = #(save.facts, save.seq)
  let unsaved = fn(why) {
    let resent = case save {
      decor.SavingChange(change:, refusals:, ..) ->
        decor.unsaved_frames(
          realm_id: rules.realm_id,
          residence: state.residence,
          decor: state.decor,
          change:,
          refusals:,
        )
      decor.SavingItem(..) | decor.SavingPlug(..) -> []
    }
    let code = case save {
      decor.SavingChange(..) | decor.SavingItem(..) -> decor.failed
      decor.SavingPlug(..) -> house.cannot_place
    }
    intent_settled(
      state:,
      seq:,
      before: [
        Log(
          level: LogWarning,
          text: decor.save_named(save:) <> " was not saved: " <> why,
        ),
      ],
      frames: [decor.result_frame(code:), ..resent],
      told: quiet,
      copied: [],
    )
  }
  case answer {
    store.DecorNotSaved -> unsaved("the store holds something else")
    store.DecorRefused(constraint:) ->
      unsaved("the database refused it by " <> constraint)
    store.DecorSaved(added:) -> {
      // Each entry a change adds is one bought; a decor made from an item was not bought.
      let state = case save {
        decor.SavingChange(..) ->
          achievements_owed_by(
            state:,
            rules:,
            subjects: list.repeat(
              achievement_earn.DecorBought,
              list.length(added),
            ),
          )
        decor.SavingPlug(..) | decor.SavingItem(..) -> state
      }
      let held_before = state.items
      let #(change, refusals, items, item_frames) = case save {
        decor.SavingChange(change:, refusals:, ..) -> #(
          change,
          refusals,
          state.items,
          [],
        )
        decor.SavingPlug(change:, ..) -> #(change, [], state.items, [])
        decor.SavingItem(item:, spend:, ..) -> {
          let #(items, item_frame) =
            item_charge.spent(items: state.items, item:, spend:)
          #(decor.no_change, [], items, option.values([item_frame]))
        }
      }
      let decor_after = decor.applied(held: state.decor, change:, added:)
      let currencies =
        list.fold(change.currencies, state.currencies, fn(held, total) {
          currency.with_amount(
            currencies: held,
            currency_type_id: total.currency_type_id,
            total: total.after,
          )
        })
      let account_currencies =
        list.fold(
          change.account_currencies,
          state.account_currencies,
          fn(held, total) {
            account_currency.saved_total(
              account_currencies: held,
              account_currency_type_id: total.currency_type_id,
              amount: total.after,
            )
          },
        )
      let frames =
        list.flatten([
          list.map(change.currencies, fn(total) {
            currency.changed_frame(
              currency_type_id: total.currency_type_id,
              total: total.after,
            )
          }),
          list.map(change.account_currencies, fn(total) {
            account_currency.total_frame(
              account_currency_type_id: total.currency_type_id,
              total: total.after,
            )
          }),
          item_frames,
        ])
      let at_home = at_home(state:, place: facts.place)
      // The residence as the save left it.
      let residence = case save {
        decor.SavingPlug(plug:, ..) ->
          option.map(state.residence, store.with_house_plug(residence: _, plug:))
        decor.SavingChange(..) | decor.SavingItem(..) -> state.residence
      }
      // On a plot the client hears of the decor. A new plug's house and plots follow for it,
      // and its building goes to the map.
      let #(decor_frames, house_frames, house_told) = case at_home, residence {
        True, Some(residence) -> {
          let decor_frames =
            decor.changed_frames(
              realm_id: rules.realm_id,
              residence:,
              held: list.append(added, change.changed),
              removed: change.removed,
            )
          case save {
            decor.SavingChange(..) | decor.SavingItem(..) -> #(
              decor_frames,
              [],
              [],
            )
            decor.SavingPlug(..) -> #(
              decor_frames,
              house.frames(
                tables: rules.tables,
                realm_id: rules.realm_id,
                owner: store.character_id_number(state.character_id),
                residence:,
              ),
              [
                map_message.StandPlugs(unit: state.unit, plugs: [
                  house.building(tables: rules.tables, residence:),
                ]),
              ],
            )
          }
        }
        _, _ -> #([], [], [])
      }
      // A refused entry is answered with what the save left.
      let refused =
        decor.refusal_frames(
          realm_id: rules.realm_id,
          residence: own_on_screen(state:),
          decor: decor_after,
          refusals:,
        )
      // The props and doors held are those of the plot stood on: on another's, a change of the
      // own decor takes none down, and the map there is told of none.
      let #(props, taken, doors_gone) = case state.visiting {
        visit.NotVisiting -> {
          let #(props, taken) =
            decor_prop.saved(held: state.props, unit: state.unit, decor_after:)
          // A new plug, or none, has other doors than the house before it.
          let #(props, doors_gone) = case save {
            decor.SavingPlug(..) ->
              decor_prop.house_changed(held: props, unit: state.unit)
            decor.SavingChange(..) | decor.SavingItem(..) -> #(props, [])
          }
          #(props, taken, doors_gone)
        }
        visit.Entering(..) | visit.Shown(..) -> #(state.props, [], [])
      }
      // The map is told of the change first, so that no visitor reads it too early for the
      // units it moves.
      let changed = case at_home {
        True -> plot_changed(unit: state.unit, save:, change:, added:)
        False -> []
      }
      let state =
        State(
          ..state,
          account_currencies:,
          decor: decor_after,
          props:,
          residence:,
        )
      let #(state, outs) =
        items_left(
          state:,
          rules:,
          now:,
          facts:,
          seq: Some(seq),
          left: ItemsLeft(
            logs: [],
            frames: list.flatten([
              frames,
              decor_frames,
              house_frames,
              refused,
            ]),
            items:,
            currencies:,
            buyback: state.buyback,
            spend_answered: None,
            timer: fn(held) {
              items_timer(before: held_before, after: held, now:)
            },
          ),
        )
      // The last place saved may be inside the house that is gone. The player changes the house
      // from outside it, so the place is saved now and not at the next turn of the save timer.
      let #(state, place_saved) = case save {
        decor.SavingPlug(..) ->
          pull(state:, rules:, now:, then: after_save.Playing)
        decor.SavingChange(..) | decor.SavingItem(..) -> #(state, [])
      }
      #(
        state,
        list.flatten([
          list.map(
            list.flatten([changed, taken, doors_gone, house_told]),
            tells_map(state:, told: _),
          ),
          outs,
          place_saved,
        ]),
      )
    }
  }
}

/// The client's 0x0151, judged by `amp_reset.take` against the level, the credits, the life and
/// the fight and the AMPs the active set holds. A refusal is logged and answered with nothing. An
/// accepted reset asks the store to save the lists it leaves and the credits left as one change:
/// the whole place save, numbered above every save before it so that an older one retried does
/// not write the removed AMPs back. The lists wait in the ask and enter the state once saved.
fn amp_reset_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: AmpResetRequest,
) -> #(State, List(Out)) {
  let held_credits = currency.credits(currencies: state.currencies)
  let player =
    amp_reset.Player(
      level: state.loaded.level,
      class_id: state.loaded.class_id,
      credits: held_credits,
      dead: facts.life.dead,
      in_combat: facts.life.in_combat,
      active_set: limited_action_set.active_set(saved: state.action_sets),
    )
  case
    amp_reset.take(
      specs: amp_spec.specs(tables: rules.tables),
      player:,
      request:,
      held: limited_action_set.held_amps(
        saved: state.action_sets,
        set: player.active_set,
      ),
    )
  {
    Error(refusal) ->
      intent_dropped(
        state:,
        seq:,
        text: "an AMP reset is refused: " <> amp_reset.describe(refusal:),
      )
    Ok(reset) -> {
      let #(saved, locks) =
        limited_action_set.reset(
          tiers: spell_tier.tiers(tables: rules.tables),
          player: builder_player(state:, rules:, facts:),
          saved: state.action_sets,
          class_bar: rules.loadout.abilities,
          remaining: reset.remaining,
        )
      let report =
        written_report(
          state:,
          place: facts.place,
          health: Some(facts.life.saved_health),
        )
      let #(saves, place_save) =
        report_save(
          state: State(..state, action_sets: saved),
          rules:,
          now:,
          report:,
        )
      let kind =
        character_ask.ResettingAmps(
          saved:,
          frames: list.append(amp_reset.answer(reset:), locks),
          seq:,
        )
      let request =
        store.Items(store.ResetAmps(
          place_save:,
          credits_held: held_credits,
          credits_after: held_credits - reset.cost,
        ))
      #(
        State(
          ..state,
          saves: character.forget_acknowledged(saves:),
          asking: Some(kind),
          report: Some(report),
        ),
        [Ask(request:, kind:)],
      )
    }
  }
}

/// The store answered an AMP reset. Saved: the lists and the credits are the ones it wrote, and
/// the unit gets the bars with the reset's frames to write first, 0x0919 last; the intent is
/// settled when the unit applied them. Not saved: a line, nothing changes or is sent, and the
/// intent is settled at once.
fn amp_reset_answered(
  state state: State,
  rules rules: Rules,
  saved saved: limited_action_set.Saved,
  frames frames: List(Frame),
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.CurrencySet(amount:) -> {
      let state =
        State(
          ..state,
          action_sets: saved,
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id: currency.credits_type,
            total: amount,
          ),
        )
      let bars =
        limited_action_set.held_bars(saved:, class_bar: rules.loadout.abilities)
      let #(state, out, wait) =
        copy_sent(
          state:,
          change: BarsChanged(bars:),
          before: list.append(frames, [
            currency.changed_frame(
              currency_type_id: currency.credits_type,
              total: amount,
            ),
          ]),
        )
      intent_settled(
        state:,
        seq:,
        before: [out],
        frames: [],
        told: quiet,
        copied: [wait],
      )
    }
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) -> {
      let #(state, lines) =
        currency_set_missed(state:, what: "the AMP reset", answer:)
      intent_settled(
        state:,
        seq:,
        before: lines,
        frames: [],
        told: quiet,
        copied: [],
      )
    }
  }
}

/// The client's 0x014E for the chair `request` names, judged by `seat.take_sit` against the
/// picture, the place, the life and what controls the player: a sit the client would not send
/// is logged and answered with nothing, and any other asks the map for the chair and waits for
/// its answer (`chair_answered`); nothing is written before it.
fn chair_sit_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: ChairSitRequest,
) -> #(State, List(Out)) {
  case
    seat.take_sit(
      request:,
      seated: state.seat,
      claiming: state.claiming,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
    )
  {
    Error(refusal) ->
      intent_dropped(state:, seq:, text: seat.describe(refusal:))
    Ok(taken) ->
      intent_settled(
        state: State(..state, claiming: Some(taken.chair_unit_id)),
        seq:,
        before: [
          tells_map(
            state:,
            told: map_message.ClaimChair(
              unit: state.unit,
              chair_unit_id: taken.chair_unit_id,
            ),
          ),
        ],
        frames: [],
        told: quiet,
        copied: [],
      )
  }
}

/// The map's answer to a claim. A chair that is the player's seats the player and writes the
/// seat set; an answer for a claim the player no longer waits on (the player died while it was
/// out) gives the chair back and writes nothing.
fn chair_claimed(
  state state: State,
  facts facts: unit_facts.Facts,
  chair_unit_id chair_unit_id: Int,
) -> #(State, List(Out)) {
  case state.claiming == Some(chair_unit_id) {
    True -> {
      let taken = seat.Seat(unit_id: facts.own_unit_id, chair_unit_id:)
      writing(State(..state, seat: Some(taken), claiming: None), [
        seat.sit_frame(seat: taken),
      ])
    }
    False -> #(state, [
      release_chair(state:, chair_unit_id:),
      Log(
        level: LogInfo,
        text: "the map held the chair "
          <> int.to_string(chair_unit_id)
          <> " for the player, who is not asking for it, so it is released",
      ),
    ])
  }
}

/// The tell that gives the chair of unit `chair_unit_id` back to the map.
fn release_chair(state state: State, chair_unit_id chair_unit_id: Int) -> Out {
  tells_map(
    state:,
    told: map_message.ReleaseChair(unit: state.unit, chair_unit_id:),
  )
}

/// A tell of the character for its map, which its unit passes on as it is.
fn tells_map(state state: State, told told: map_message.CharacterTold) -> Out {
  ToUnit(unit_message.TellMap(from: state.address, told:))
}

/// The client's 0x037E, read by `seat.emoted`: the stand-up of a seated player clears the seat
/// and writes the seat set to chair 0, a message the client would not send is logged, and any
/// other writes nothing.
fn emoted(
  state state: State,
  rules rules: Rules,
  request request: EmoteRequest,
) -> #(State, List(Out)) {
  let #(state, seated) = case seat.emoted(request:, seated: state.seat) {
    seat.Stands(frame:) -> stood(state:, frame:)
    seat.Unanswered -> #(state, [])
    seat.Refused(refusal:) -> #(state, [
      Log(level: LogWarning, text: seat.describe(refusal:)),
    ])
  }
  // Only an aimed emote that a slot names asks the unit what it is aimed at (`opcode.0x37e`).
  let asks =
    request.has_target == 1
    && achievement_earn.emote_named(
      tables: rules.tables,
      emote_id: request.emote_id,
    )
  use <- bool.guard(when: !asks, return: #(state, seated))
  let #(state, probed) =
    fired(
      state:,
      trigger: character_message.EmoteAt(
        emote_id: request.emote_id,
        target_unit_id: request.target_unit_id,
      ),
    )
  #(state, list.append(seated, probed))
}

/// The emote `emote_id` aimed at the unit `target_unit_id`, as the unit's facts show it: a
/// creature owes the achievements a slot of which names it with the emote, anything else nothing.
fn emoted_at(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  emote_id emote_id: Int,
  target_unit_id target_unit_id: Int,
) -> State {
  case dict.get(facts.units, target_unit_id) {
    Ok(unit_facts.Creature(talkable:)) ->
      achievements_owed_by(state:, rules:, subjects: [
        achievement_earn.EmotedAt(
          emote_id:,
          creature_id: talkable.creature_id.value,
        ),
      ])
    Ok(unit_facts.Object(..)) | Ok(unit_facts.AnotherPlayer(..)) | Error(Nil) ->
      state
  }
}

/// The seat of the player ends: the seat set to chair 0 is written and the chair goes back to
/// the map, which tells every connection that shows it, the sitter's too.
fn stood(state state: State, frame frame: Frame) -> #(State, List(Out)) {
  let released = case state.seat {
    Some(seat.Seat(chair_unit_id:, ..)) -> [
      release_chair(state:, chair_unit_id:),
    ]
    None -> []
  }
  let #(state, written) = writing(State(..state, seat: None), [frame])
  #(state, list.append(released, written))
}

/// The ability builder's save, judged against the level, the points, the book, and the life
/// and combat the facts hold.
fn bars_saved(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  save save: ActionSetSave,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let tables = rules.tables
  limited_action_set.take(
    unlocks: limited_action_set.unlocks(tables:),
    tiers: spell_tier.tiers(tables:),
    amps: amp_spec.specs(tables:),
    player: builder_player(state:, rules:, facts:),
    saved: state.action_sets,
    class_bar: rules.loadout.abilities,
    save:,
  )
  |> sets_answered(state:, rules:, seq:, judged: _)
}

/// The client's 0x0174, judged against the open sets and the life and combat the facts hold.
fn set_switched(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  request request: ActionSetSwitchRequest,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  limited_action_set.switch(
    tiers: spell_tier.tiers(tables: rules.tables),
    player: builder_player(state:, rules:, facts:),
    saved: state.action_sets,
    class_bar: rules.loadout.abilities,
    index: request.action_set_index,
  )
  |> sets_answered(state:, rules:, seq:, judged: _)
}

/// The end of a save and of a switch of the action sets, from what the rule `judged`. The answer
/// goes with the copy of the bars when what the unit reads changes, so it is written before the
/// standing spells the new AMPs start; when that does not change, it settles the intent at once.
fn sets_answered(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  judged judged: #(limited_action_set.Saved, List(limited_action_set.Effect)),
) -> #(State, List(Out)) {
  let #(saved, effects) = judged
  let #(logs, answer, _) =
    sorted(effects:, by: fn(effect) {
      case effect {
        limited_action_set.Send(frame:) -> AsFrame(frame:)
        limited_action_set.Log(level:, text:) -> AsLine(level:, text:)
      }
    })
  let class_bar = rules.loadout.abilities
  let bars = limited_action_set.held_bars(saved:, class_bar:)
  let changed =
    bars != limited_action_set.held_bars(saved: state.action_sets, class_bar:)
  let state = State(..state, action_sets: saved)
  case changed {
    False -> {
      let #(barrier, release) =
        barrier.intent_decided(
          barrier: state.barrier,
          seq:,
          waits: [],
          frames: answer,
        )
      #(State(..state, barrier:), list.append(logs, released(release:)))
    }
    True -> {
      let #(state, out, wait) =
        copy_sent(state:, change: BarsChanged(bars:), before: answer)
      let #(barrier, release) =
        barrier.intent_decided(
          barrier: state.barrier,
          seq:,
          waits: [wait],
          frames: [],
        )
      #(
        State(..state, barrier:),
        list.flatten([logs, [out], released(release:)]),
      )
    }
  }
}

/// The player the action sets' rules read: the level with its points, book and gates, and the
/// life and fight of the facts.
fn builder_player(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
) -> limited_action_set.Player {
  let tables = rules.tables
  let level = state.loaded.level
  limited_action_set.Player(
    level:,
    class_id: state.loaded.class_id,
    points_total: ability_points.total(tables:, level:),
    book: ability_book.book(tables:, loadout: rules.loadout, level:),
    gates: ability_book.gates(loadout: rules.loadout, level:),
    dead: facts.life.dead,
    in_combat: facts.life.in_combat,
  )
}

/// A gain of experience, whatever its source: the experience is the character's and so is the
/// level, with the gear its worn items give at it. A gain with no rise is the character's
/// 0x1ac alone. A rise is one copy of the level to the unit, which carries the 0x1ac before
/// the unit's 0x938 and the points and abilities after it, and until the unit applies it the
/// character holds every frame of its own (part 0 decision 1).
fn gained(
  state state: State,
  rules rules: Rules,
  now now: Now,
  credited credited: Credited,
  told told: Option(Told),
) -> #(State, List(Out)) {
  let Credited(progress:, effects:) = credited
  let extra = option.unwrap(told, quiet)
  let gains =
    list.filter_map(effects, fn(effect) {
      case effect {
        GainSent(gain:, rest:, kind:, unit_id:) ->
          Ok(character_frame.experience_gained_frame(
            gain:,
            rest:,
            kind:,
            unit_id:,
          ))
        LevelRose(..) -> Error(Nil)
      }
    })
  let rose =
    list.any(effects, fn(effect) { effect == LevelRose(progress.level) })
  let from_level = state.loaded.level
  let state =
    State(
      ..state,
      experience: progress.experience,
      rest_experience: progress.rest_experience,
      loaded: store.Character(..state.loaded, level: progress.level),
    )
  // A rise is the character's own event for the level rows (types 54).
  let state = case rose {
    True ->
      achievements_owed_by(state:, rules:, subjects: [
        achievement_earn.LevelReached(level: progress.level),
      ])
    False -> state
  }
  let #(state, written) = case rose {
    False -> {
      let #(state, outs) =
        writing(state:, frames: list.append(gains, extra.frames))
      #(state, outs)
    }
    True -> {
      let tables = rules.tables
      let after_stat =
        list.append(
          ability_points.after_rise(
            tables:,
            from_level:,
            to_level: progress.level,
            spent: limited_action_set.points_spent(
              tiers: spell_tier.tiers(tables:),
              saved: state.action_sets,
            ),
          ),
          ability_book_frame.granted(
            character_number: store.character_id_number(
              state.loaded.character_id,
            ),
            loadout: rules.loadout,
            plans: spell_plan.plans_with_later(tables:),
            from_level:,
            to_level: progress.level,
            held_amps: limited_action_set.held_amps(
              saved: state.action_sets,
              set: _,
            ),
          ),
        )
      // A rise that first opens the essence pool tells the client the day's rotation, which the
      // quest reward window lists and the grant pays at once.
      let rotation =
        reward_rotation.rise_frames(
          tables:,
          numbers: rules.numbers,
          quests: state.quests,
          from_level:,
          to_level: progress.level,
          at_ms: step.unix_milliseconds(now:),
        )
      let worn =
        gear.of_items(tables:, items: state.items, level: progress.level)
      let #(counted, revision) =
        barrier.sent(barrier: state.barrier, kind: LevelKind)
      let #(counted, gear_revision) =
        barrier.sent(barrier: counted, kind: GearKind)
      #(State(..state, gear: worn, barrier: counted), [
        ToUnit(unit_message.Copy(
          from: state.address,
          revision:,
          change: LevelChanged(
            level: progress.level,
            gear: worn,
            gear_revision:,
            after_stat: list.flatten([
              after_stat,
              rotation,
              extra.frames,
              calls_due_in(state:, rules:),
            ]),
          ),
          before: gains,
        )),
      ])
    }
  }
  // A gain that told nothing of the quests leaves the copy of them to the caller, whose intent
  // may wait for it.
  case told {
    None -> #(state, written)
    Some(told) -> {
      let #(state, tail, _) = tail_outs(state:, told:)
      #(state, list.append(written, tail))
    }
  }
}

// ---- what the quest log made, in the order the client reads it ----

/// What a decision about the quest log made: the frames it tells the client (the progress and
/// state, then the buttons), the moves of the quest deadline timer, and the units a use took out
/// of sight, in order.
type Told {
  Told(frames: List(Frame), moves: List(DeadlineTimer), released: List(Int))
}

const quiet = Told(frames: [], moves: [], released: [])

/// `second` after `first`.
fn then_told(first first: Told, second second: Told) -> Told {
  Told(
    frames: list.append(first.frames, second.frames),
    moves: list.append(first.moves, second.moves),
    released: list.append(first.released, second.released),
  )
}

/// What one effect of a rule is to the character: a log line, a frame of the character's own, an
/// out of another kind that the shell carries, or no out.
type Sorted(carried) {
  AsLine(level: LogLevel, text: String)
  AsFrame(frame: Frame)
  AsCarried(carried: carried)
  AsNothing
}

/// The effects of a rule sorted by what `by` says each is: the log lines as outs, the frames and
/// the carried ones, each kept in the order the rule made them.
fn sorted(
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
fn in_order(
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
fn writing(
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
fn copy_sent(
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

/// The moves of the deadline timer, the copy of the quests the unit reads when what it reads
/// changed (with the wait an intent has on it), and the units to take out of sight: the outs
/// that follow the frames.
fn tail_outs(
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
fn event_outs(state state: State, told told: Told) -> #(State, List(Out)) {
  let #(state, written) = writing(state:, frames: told.frames)
  let #(state, tail, _) = tail_outs(state:, told:)
  #(state, list.append(written, tail))
}

/// A client intent decided: `before` are its log lines, `frames` the frames it writes after the
/// unit's burst, and `told` what its log changes made, whose tail goes out first; the intent
/// is settled when the unit applied each copy it sent: the copies `copied` before it and those
/// its log changes made.
fn intent_settled(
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

fn event_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  event event: character_message.Event,
) -> #(State, List(Out)) {
  case event {
    character_message.TradeTold(tell:) ->
      trade_decided(
        state:,
        decided: trade.told(
          trade: state.trade,
          player: trade_player(state:, rules:, facts:),
          tell:,
        ),
      )
    character_message.Gathered(gathered:) ->
      gather_taken(state:, rules:, gathered:, facts:)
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
          hostile: killed_hostile(state:, rules:, credit:),
        )
      let before = state.quests
      let #(state, told) = counted_by(state:, rules:, now:, facts:, event:)
      let state =
        path_subjects_owed(state:, rules:, subjects: [
          path_mission.Killed(unit: slain),
        ])
      case credit.share {
        // A collect item of such a kill has no corpse to lie on: it goes to the bags, as for
        // a use.
        kill_credit.QuestOnly -> {
          let state =
            collect_owed_by(state:, rules:, log: before, event:, corpse: None)
          event_outs(state:, told:)
        }
        kill_credit.Full ->
          killed_in_full(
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
        counted_by(state:, rules:, now:, facts:, event: counted)
      let state =
        collect_owed_by(
          state:,
          rules:,
          log: before,
          event: counted,
          corpse: None,
        )
      let state =
        achievements_owed_by(
          state:,
          rules:,
          subjects: used_creatures(event: counted),
        )
      let state =
        path_subjects_owed(state:, rules:, subjects: used_units(event: counted))
      event_outs(state:, told:)
    }
    character_message.Advanced(advances:, with:) -> {
      let #(state, told) =
        advanced_by(state:, rules:, now:, facts:, advancing: fn(log) {
          quest_advance.advance(
            log:,
            tables: rules.tables,
            advances:,
            with:,
            now_ms: now.monotonic_ms,
          )
        })
      event_outs(state:, told:)
    }
    character_message.Moved -> {
      let #(state, told) = settled_by(state:, rules:, now:, facts:)
      event_outs(state:, told:)
    }
    character_message.ZoneChanged(world_zone_id:) ->
      zone_reported(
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
        Some(frame) -> stood(state:, frame:)
        None -> #(State(..state, claiming: None), [])
      }
      let #(state, worn) = worn_by_death(state:, rules:, now:, facts:)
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
          chair_claimed(state:, facts:, chair_unit_id:)
        map_answer.ChairRefused(chair_unit_id: _) -> #(
          State(..state, claiming: None),
          [],
        )
        map_answer.PlotChanged(change:) -> visit_changed(state:, change:)
        map_answer.PropStood(decor_id:, unit_id:) ->
          writing(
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
        zone_reported(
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
        channels_decided(
          state:,
          decided: custom_channels.terrain_ready(state: state.channels),
        )
      #(state, list.append(zoned, channelled))
    }
  }
}

/// What a kill owed in full gives besides the quest objectives and path missions already
/// counted: the drops, the collect items on the corpse, the achievements, the challenge and the
/// experience. `before` is the quest log as it was before the kill.
fn killed_in_full(
  state state: State,
  rules rules: Rules,
  now now: Now,
  credit credit: Credit,
  slain slain: target_group.Unit,
  before before: quest_log.QuestLog,
  event event: objective_event.Event,
  told told: Told,
) -> #(State, List(Out)) {
  let corpse =
    loot_holder.Corpse(
      unit_id: credit.unit_id,
      place: credit.place,
      deadline_ms: now.monotonic_ms + credit.corpse_for_ms,
    )
  let state = loot_owed_by(state:, rules:, credit:, corpse:)
  let state =
    collect_owed_by(state:, rules:, log: before, event:, corpse: Some(corpse))
  let state =
    achievements_owed_by(state:, rules:, subjects: [
      achievement_earn.Creature(credit.creature_id.value),
      achievement_earn.KilledUnit(unit: slain),
    ])
  // The kill counts for the challenge the player has started, whose frames go before the
  // experience's.
  let #(state, challenged) =
    challenge_stepped(
      state:,
      now:,
      before: challenge.next_deadline(state.challenges),
      step: challenge.killed(
        tables: rules.tables,
        book: state.challenges,
        owner: track_owner(state:),
        now_ms: now.monotonic_ms,
        unit: slain,
      ),
    )
  let base =
    experience.kill_gain(
      credit:,
      player_level: state.loaded.level,
      tables: rules.tables,
      numbers: rules.numbers,
    )
  let #(state, guilded) = guild_earned(state:, rules:, experience: base)
  let #(state, outs) =
    gained(
      state:,
      rules:,
      now:,
      credited: experience.credited(
        progress: Progress(
          experience: state.experience,
          level: state.loaded.level,
          rest_experience: state.rest_experience,
        ),
        base:,
        unit_id: credit.unit_id,
        tables: rules.tables,
      ),
      told: Some(told),
    )
  #(state, list.flatten([challenged, guilded, outs]))
}

/// A kill paid in full tells the guild the experience it gives before the stop at the highest
/// level, with the characters of the group.
fn guild_earned(
  state state: State,
  rules rules: Rules,
  experience experience: Int,
) -> #(State, List(Out)) {
  guild_decided(
    state:,
    decided: guild.earned(
      state: state.guild,
      player: guild_player(state:, rules:),
      experience:,
      group: list.map(group.members(group: state.group), fn(member) {
        store.character_id(member.character_id)
      }),
    ),
  )
}

/// Whether the unit a kill's credit names is Hostile to the player: its faction's level to the
/// player's faction, the standings the character holds first (`GetUnitDispositionTo`
/// `0x14045a950`, faction-level branch; `faction_level.level_with`). A unit with no faction has
/// faction id 0, which `level_with` answers as Neutral. Gap: a unit that holds the player on its
/// threat list is Hostile whatever its faction, which the server does not compute (`credit_for`
/// runs before the strike's threat is added), so a Neutral unit the player kills is not Hostile
/// here. The other unit's faction is the spawn's Faction2 and the player's is the character's,
/// as `asker_of` states.
fn killed_hostile(
  state state: State,
  rules rules: Rules,
  credit credit: Credit,
) -> Bool {
  faction_level.hostile_with(
    levels: faction_level.of(tables: rules.tables),
    held: fn(faction) {
      reputation_standing.held(standings: state.standings, faction2_id: faction)
    },
    from: state.loaded.faction_id,
    to: credit.faction_id.value,
  )
}

/// The player's quests as the checks of the quest rules read them, at `place`: the wearer's
/// own player and checker (`wearer.of`: the character's row and level, the world and zone of
/// the place, the items it holds and its ability book), its factions (a player's unit is made
/// with the character's faction as both, and nothing changes either), the log and the
/// standings.
fn asker_of(
  state state: State,
  rules rules: Rules,
  place place: start_place.Place,
) -> quest.Asker {
  asker_from(state:, wearer: wearer_of(state:, rules:, place:))
}

/// The asker made from a wearer that is already built, so a caller that needs both builds the
/// wearer once.
fn asker_from(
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

/// What an event does to the log, and then what that opens, counted as well (`settle`).
fn counted_by(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  event event: objective_event.Event,
) -> #(State, Told) {
  advanced_by(state:, rules:, now:, facts:, advancing: fn(log) {
    objective.advance(
      log:,
      tables: rules.tables,
      event:,
      reused: rules.quests.reused_unit_objectives,
      scripts: rules.quests.script_rows,
      now_ms: now.monotonic_ms,
    )
  })
}

/// The log after `advancing` moved it and after what that opened is counted as well.
fn advanced_by(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  advancing advancing: fn(quest_log.QuestLog) -> objective.Advanced,
) -> #(State, Told) {
  let advanced = advancing(state.quests)
  let settled = settle(state:, rules:, now:, facts:, log: advanced.log)
  told(
    state:,
    rules:,
    now:,
    advanced: objective.Advanced(
      log: settled.log,
      effects: list.append(advanced.effects, settled.effects),
    ),
  )
}

/// What the player holds changed in a way the connection still decides: what that opens is
/// counted, and the unit gets the gear the worn items now give when that changed.
fn held_changed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let #(state, told) = settled_by(state:, rules:, now:, facts:)
  let #(state, outs) = event_outs(state:, told:)
  let #(state, geared, _) = gear_copied(state:, rules:)
  #(state, list.append(outs, geared))
}

/// A development command's `!quest N done`, in the order its frames are written: the info line,
/// 0x35C state 3, the quest deadline timer moved from the log before to the log after, what the
/// completion opens counted (a quest that waits on this one finishes, and a finished quest no
/// creature receives is completed by the server at the end of the input), and one system line.
/// A quest the log holds finished writes one system line and changes nothing.
fn quest_done(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  quest_id quest_id: Int,
) -> #(State, List(Out)) {
  let quest = int.to_string(quest_id)
  let unix_ms = step.unix_milliseconds(now:)
  case
    quest_log.finished(
      log: state.quests,
      quest_id:,
      tables: rules.tables,
      numbers: rules.numbers,
      unix_ms:,
    )
  {
    True ->
      writing(state:, frames: [
        chat.system_line_frame(text: "quest " <> quest <> " is already done"),
      ])
    False -> {
      let log =
        quest_log.complete(
          log: state.quests,
          quest_id:,
          at_seconds: unix_ms / 1000,
        )
      let moves =
        deadline_timer.moved(
          before: quest_log.next_deadline(log: state.quests),
          after: quest_log.next_deadline(log:),
          now_ms: now.monotonic_ms,
        )
      let state = bounties_judged(state: State(..state, quests: log), rules:)
      let #(state, told) =
        writing(state:, frames: [
          quest_log.quest_state_frame(quest_id:, state: 3, objective_id: 0),
        ])
      let #(state, settled) = held_changed(state:, rules:, now:, facts:)
      let #(state, said) =
        writing(state:, frames: [
          chat.system_line_frame(text: "quest " <> quest <> " completed"),
        ])
      #(
        state,
        list.flatten([
          [
            Log(
              level: LogInfo,
              text: "dev command !quest " <> quest <> " done: completed",
            ),
          ],
          told,
          list.map(moves, fn(move) { MovesDeadline(timer: OfQuests, move:) }),
          settled,
          said,
        ]),
      )
    }
  }
}

/// What the player holds or the place they stand at opens, counted.
fn settled_by(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, Told) {
  told(
    state:,
    rules:,
    now:,
    advanced: settle(state:, rules:, now:, facts:, log: state.quests),
  )
}

fn settle(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  log log: quest_log.QuestLog,
) -> objective.Advanced {
  let tables = rules.tables
  objective.settle_on(
    log:,
    tables:,
    items: state.items,
    zones: top_zone.chain_or_zone(
      tables:,
      world_zone_id: start_place.world_zone_id(facts.place),
    ),
    facts:,
    numbers: rules.numbers,
    arrival_objectives: rules.quests.arrival_objectives,
    scripts: rules.quests.script_rows,
    held_objectives: rules.quests.held_objectives,
    unix_ms: step.unix_milliseconds(now:),
    now_ms: now.monotonic_ms,
    materials: state.materials,
    tradeskills: state.tradeskills,
  )
}

/// The state keeping the log the rule returned, the buttons it opens and the quests it owes the
/// player's completion, and what is told for it: the progress and state frames, the button
/// changes after them, the deadline timer's move, and the units a use takes out of sight. The
/// server's completion of a quest sends nothing here: it is queued once, and
/// `Completing` takes it.
fn told(
  state state: State,
  rules rules: Rules,
  now now: Now,
  advanced advanced: objective.Advanced,
) -> #(State, Told) {
  let held = state.buttons
  let buttons =
    objective.buttons(
      log: advanced.log,
      tables: rules.tables,
      scripts: rules.quests.script_rows,
    )
  let completing =
    list.fold(advanced.effects, state.completing, fn(queued, effect) {
      case effect {
        objective.CompleteByServer(quest_id:) ->
          case list.contains(queued, quest_id) {
            True -> queued
            False -> list.append(queued, [quest_id])
          }
        objective.SendProgress(..)
        | objective.SendState(..)
        | objective.ReleaseUnit(..) -> queued
      }
    })
  #(
    State(..state, quests: advanced.log, buttons:, completing:),
    Told(
      frames: list.append(
        objective.frames(effects: advanced.effects),
        list.map(objective.button_changes(held:, now: buttons), fn(change) {
          objective.button_frame(change:)
        }),
      ),
      moves: deadline_timer.moved(
        before: quest_log.next_deadline(log: state.quests),
        after: quest_log.next_deadline(log: advanced.log),
        now_ms: now.monotonic_ms,
      ),
      released: list.filter_map(advanced.effects, fn(effect) {
        case effect {
          objective.ReleaseUnit(unit_id:) -> Ok(unit_id)
          objective.SendProgress(..)
          | objective.SendState(..)
          | objective.CompleteByServer(..) -> Error(Nil)
        }
      }),
    ),
  )
}

// ---- the client's talk, quest messages and turn-in ----

/// The player's faction: a character's is Exile or Dominion.
fn faction_of(state state: State) -> player_faction.PlayerFaction {
  let assert Ok(faction) =
    player_faction.faction_of(faction_id: state.loaded.faction_id)
    as "a character's faction is Exile or Dominion (start_place)"
  faction
}

/// The player's own standing for the rules that talk to units.
fn standing_of(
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
fn trade_effects(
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

/// A request to talk to a unit: the dialog or the vendor's window opens (a tradeskill trainer's window
/// is the client's own, so the server sends nothing), and a talk to a creature an objective names
/// is counted, after the dialog is opened. The result sets the one window the player holds.
fn talked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: interaction.Asked,
) -> #(State, List(Out)) {
  let tables = rules.tables
  let taken =
    interaction.take(
      asked:,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables:,
      vendors: rules.quests.vendors,
      offers: fn(creature) {
        quest.offers(
          tables:,
          asker: asker_of(state:, rules:, place: facts.place),
          creature:,
        )
      },
      talk_targets: objective.talk_targets(log: state.quests, tables:),
      tradeskills: state.tradeskills,
      taxi_nodes: state.taxi_nodes,
      logged: state.logged,
    )
  let window = interaction.after(window: taken.window, held: state.window)
  let state = State(..state, logged: taken.logged, window:)
  let #(state, logs, frames, told, unlock, tells) =
    list.fold(
      taken.effects,
      #(state, [], [], quiet, None, []),
      fn(so_far, effect) {
        let #(state, logs, frames, told, unlock, tells) = so_far
        case effect {
          interaction.Log(level:, text:) -> #(
            state,
            list.append(logs, [Log(level:, text:)]),
            frames,
            told,
            unlock,
            tells,
          )
          interaction.OpenDialog(unit_id:) -> #(
            tools_owed(state:, rules:, facts:, unit_id:),
            logs,
            list.append(frames, [character_frame.dialog_open_frame(unit_id:)]),
            told,
            unlock,
            tells,
          )
          interaction.TalkedTo(target:, checklist_index:) -> {
            let #(state, counted) =
              counted_by(
                state:,
                rules:,
                now:,
                facts:,
                event: objective_event.TalkedTo(target:, checklist_index:),
              )
            #(
              state,
              logs,
              list.append(frames, counted.frames),
              then_told(first: told, second: Told(..counted, frames: [])),
              unlock,
              tells,
            )
          }
          // The tell goes after the frames, so that the dialog's 0x0357 is before what the goal's
          // end sends (`opcode.0x357.order`).
          interaction.TellTalk(unit_id:) -> #(
            state,
            logs,
            frames,
            told,
            unlock,
            [
              tells_map(
                state:,
                told: map_message.TalkedInCopy(unit: state.unit, unit_id:),
              ),
            ],
          )
          interaction.OpenVendor(unit_id:, vendor:) -> #(
            state,
            logs,
            list.append(frames, [
              character_frame.vendor_items_frame(unit_id:, vendor:),
              character_frame.buyback_list_frame(
                tables: rules.tables,
                entries: state.buyback.entries,
              ),
            ]),
            told,
            unlock,
            tells,
          )
          interaction.RefuseVendor(unit_id:, code:) -> #(
            state,
            logs,
            list.append(frames, [
              character_frame.generic_error_frame(code:),
              character_frame.vendor_refused_frame(unit_id:),
            ]),
            told,
            unlock,
            tells,
          )
          interaction.UnlockTaxiNode(node_id:) -> #(
            state,
            logs,
            frames,
            told,
            Some(node_id),
            tells,
          )
        }
      },
    )
  case unlock {
    Some(node_id) ->
      asks_store(
        state:,
        request: store.TaxiNodes(store.SaveTaxiNode(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          taxi_node_id: node_id,
        )),
        kind: character_ask.SavingTaxiNode(node_id:, seq:),
      )
    None -> {
      let #(state, outs) =
        intent_settled(state:, seq:, before: logs, frames:, told:, copied: [])
      #(state, list.append(outs, tells))
    }
  }
}

/// The state owing the gathering tools a talk with the unit gives (`tool_grant.owed`), which
/// the end of the input grants.
fn tools_owed(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  unit_id unit_id: Int,
) -> State {
  case dict.get(facts.units, unit_id) {
    Ok(unit_facts.Creature(talkable:)) | Ok(unit_facts.Object(talkable:)) -> {
      let owed =
        tool_grant.owed(
          harvest: rules.harvest,
          tables: rules.tables,
          view: quest_log.view(log: state.quests),
          items: state.items,
          creature_id: talkable.creature_id,
        )
        |> list.map(character.Tool)
        |> list.filter(fn(tool) { !list.contains(state.loot_owed, tool) })
      State(..state, loot_owed: list.append(state.loot_owed, owed))
    }
    Ok(unit_facts.AnotherPlayer(..)) | Error(Nil) -> state
  }
}

/// One of the six quest messages: the log it leaves, the 0x35C that tells the client, and then
/// what a quest taken while the player holds what it asks for, or stands where a visit asks,
/// counts at once.
fn quest_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: quest.Asked,
) -> #(State, List(Out)) {
  let taken =
    quest.take(
      asked:,
      asker: asker_of(state:, rules:, place: facts.place),
      standing: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      now_ms: now.monotonic_ms,
      logged: state.logged,
    )
  let #(gift_logs, gift) = pushed_at_accept(state:, rules:, now:, taken:)
  case gift {
    Some(Ok(vendor_purchase.Refused(effects:, logged:))) -> {
      let #(logs, frames) = trade_effects(effects:)
      intent_settled(
        state: State(..state, logged:),
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    }
    Some(taking) -> {
      let #(state, answered) =
        quest_taken(state:, rules:, now:, seq:, facts:, taken:)
      let #(state, asked) =
        purchase_decided(
          state:,
          rules:,
          facts:,
          seq: None,
          before: [],
          taken: taking,
        )
      #(state, list.append(answered, asked))
    }
    None -> {
      let #(state, answered) =
        quest_taken(state:, rules:, now:, seq:, facts:, taken:)
      #(state, list.append(gift_logs, answered))
    }
  }
}

/// The purchase of the item the quest `taken` accepts pushes: none for a message that accepts
/// no quest or a quest that owes nothing, with the log line of an item the tables cannot give.
/// The purchase carries the reasons logged so far, those of `taken` among them.
fn pushed_at_accept(
  state state: State,
  rules rules: Rules,
  now now: Now,
  taken taken: quest.Taken,
) -> #(List(Out), Option(Result(vendor_purchase.Taken, vendor_trade.Refusal))) {
  // The accept read the quest's row, so only a message that accepts nothing finds none.
  let accepted =
    list.find_map(taken.effects, fn(effect) {
      case effect {
        quest.SendState(quest_id:, state: 1, ..) ->
          quest2.get(tables: rules.tables, id: Quest2Id(quest_id))
          |> result.map(fn(row) { #(quest_id, row) })
        quest.SendState(..) | quest.Log(..) -> Error(Nil)
      }
    })
  case accepted {
    Error(Nil) -> #([], None)
    Ok(#(quest_id, row)) ->
      case
        pushed_item.owed(
          quest: row,
          tables: rules.tables,
          items: state.items,
          materials: state.materials,
        )
      {
        pushed_item.Nothing -> #([], None)
        pushed_item.NoItem(item2_id:) -> #(
          [
            Log(
              level: LogWarning,
              text: "quest "
                <> int.to_string(quest_id)
                <> " is accepted without the item "
                <> int.to_string(item2_id.value)
                <> " it pushes, which the tables do not give",
            ),
          ],
          None,
        )
        pushed_item.Item(item2_id:, count:) -> #(
          [],
          Some(vendor_purchase.pushed(
            item2_id:,
            count:,
            materials: state.materials,
            items: state.items,
            currencies: state.currencies,
            tables: rules.tables,
            now_unix_ms: step.unix_milliseconds(now:),
            logged: taken.logged,
          )),
        )
      }
  }
}

/// The log `taken` leaves and the answer to the quest message that made it.
fn quest_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  taken taken: quest.Taken,
) -> #(State, List(Out)) {
  let first =
    Told(
      frames: [],
      moves: deadline_timer.moved(
        before: quest_log.next_deadline(log: state.quests),
        after: quest_log.next_deadline(log: taken.log),
        now_ms: now.monotonic_ms,
      ),
      released: [],
    )
  let state = State(..state, quests: taken.log, logged: taken.logged)
  let logs =
    list.filter_map(taken.effects, fn(effect) {
      case effect {
        quest.Log(level:, text:) -> Ok(Log(level:, text:))
        quest.SendState(..) -> Error(Nil)
      }
    })
  let frames =
    list.filter_map(taken.effects, fn(effect) {
      case effect {
        quest.SendState(quest_id:, state:, objective_id:) ->
          Ok(quest_log.quest_state_frame(quest_id:, state:, objective_id:))
        quest.Log(..) -> Error(Nil)
      }
    })
  let #(state, settled) = settled_by(state:, rules:, now:, facts:)
  intent_settled(
    state:,
    seq:,
    before: logs,
    frames: list.append(frames, settled.frames),
    told: then_told(first:, second: Told(..settled, frames: [])),
    copied: [],
  )
}

/// The client's 0x035D: a refusal is answered at once; an accepted turn-in asks the store, the
/// intent staying unsettled until the answer.
fn turn_in_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  message message: quest_turn_in_message.QuestTurnIn,
) -> #(State, List(Out)) {
  let tables = rules.tables
  let wearer = wearer_of(state:, rules:, place: facts.place)
  case
    quest_turn_in.take(
      message:,
      asker: asker_from(state:, wearer:),
      standing: standing_of(state:, place: facts.place),
      facts:,
      progress: Progress(
        experience: state.experience,
        level: state.loaded.level,
        rest_experience: state.rest_experience,
      ),
      currencies: state.currencies,
      standings: state.standings,
      tradeskills: state.tradeskills,
      reward_tracks: state.reward_tracks,
      wearer:,
      life: facts.life,
      tables:,
      unix_seconds: step.unix_seconds_of(now:),
      unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    )
  {
    quest_turn_in.Refused(effects:, logged:) -> {
      let #(logs, frames) = trade_effects(effects:)
      let state = State(..state, logged:)
      intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    }
    quest_turn_in.Asks(turn_in:, effects:, logged:) ->
      start_turn_in(
        state: State(..state, logged:),
        rules:,
        now:,
        turn_in:,
        effects:,
        facts:,
        seq: Some(seq),
      )
  }
}

/// The server's completion of the next quest it owes the player, taken at the end of an input
/// that goes on with the player in the world: a refusal is logged once and the next is taken; one
/// the rule accepts asks the store like a turn-in.
fn completing(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.completing, state.asking, state.rolling {
    [quest_id, ..rest], None, None -> {
      let state = State(..state, completing: rest)
      let tables = rules.tables
      let wearer = wearer_of(state:, rules:, place: facts.place)
      case
        quest_turn_in.completed_by_server(
          quest_id:,
          asker: asker_from(state:, wearer:),
          progress: Progress(
            experience: state.experience,
            level: state.loaded.level,
            rest_experience: state.rest_experience,
          ),
          currencies: state.currencies,
          standings: state.standings,
          tradeskills: state.tradeskills,
          wearer:,
          tables:,
          unix_seconds: step.unix_seconds_of(now:),
          unix_ms: step.unix_milliseconds(now:),
          logged: state.logged,
        )
      {
        quest_turn_in.Refused(effects:, logged:) -> {
          let #(logs, frames) = trade_effects(effects:)
          let #(state, written) =
            writing(state: State(..state, logged:), frames:)
          let #(state, more) = completing(state:, rules:, now:, facts:)
          #(state, list.flatten([logs, written, more]))
        }
        quest_turn_in.Asks(turn_in:, effects:, logged:) ->
          start_turn_in(
            state: State(..state, logged:),
            rules:,
            now:,
            turn_in:,
            effects:,
            facts:,
            seq: None,
          )
      }
    }
    [], None, None ->
      case state.events_won {
        [won, ..rest] ->
          event_paid(
            state: State(..state, events_won: rest),
            rules:,
            now:,
            won:,
            facts:,
          )
        [] ->
          case character.owes_home(state:) {
            True ->
              settle_asked(
                state: State(..state, home_asked: True),
                rules:,
                asker: character_ask.HousingQuest,
              )
            False -> hobbies_reconciled(state:, rules:, now:, facts:)
          }
      }
    _, _, _ -> #(state, [])
  }
}

/// The pay of a won public event asked of the store as a turn-in is: one transaction, so the
/// character is paid it whole or not at all, and once, since it has left the queue. A pay the
/// store does not save is not asked again.
fn event_paid(
  state state: State,
  rules rules: Rules,
  now now: Now,
  won won: character.Won,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  start_turn_in(
    state:,
    rules:,
    now:,
    turn_in: public_event_pay.turn_in(
      event_id: won.event_id,
      reward: won.reward,
      log: state.quests,
      progress: Progress(
        experience: state.experience,
        level: state.loaded.level,
        rest_experience: state.rest_experience,
      ),
      currencies: state.currencies,
      tables: rules.tables,
    ),
    effects: [],
    facts:,
    seq: None,
  )
}

/// The hobbies a level-up gave (`State.hobbies_owed`), asked of the store in one save before
/// the titles. They are taken off as they are asked: a save the store did not make is made again
/// by the next play's load.
fn hobbies_reconciled(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.hobbies_owed {
    [] -> titles_reconciled(state:, rules:, now:, facts:)
    changes ->
      tradeskills_asked(
        state: State(..state, hobbies_owed: []),
        rules:,
        changes:,
        facts:,
        seq: None,
      )
  }
}

/// The titles the character is owed (`State.titles_owed`: those the load found missing, those
/// a turn-in's achievements name and those the path's rewards give), taken after the quests:
/// the first is asked of the store as an earn's title is, with the same epoch fence, and the
/// others follow its answers. The server's choice: the title is repaired at the next play,
/// not saved in the transaction of the achievement, so that a title lost between the two saves
/// (a lost answer, a crash, a logout) is granted when its achievement is next loaded. A title
/// the character owns by then, or whose row is gone, is skipped; when none is asked the input
/// goes on to the reward recipes.
fn titles_reconciled(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.titles_owed {
    [] -> recipes_reconciled(state:, rules:, now:, facts:)
    owed -> {
      let #(state, asked) =
        titles_asked(
          state: State(..state, titles_owed: []),
          rules:,
          titles: owed,
          received_unix_seconds: step.unix_seconds_of(now:),
        )
      case asked {
        [] -> recipes_reconciled(state:, rules:, now:, facts:)
        _ -> #(state, asked)
      }
    }
  }
}

/// The recipes owed to the character, all asked in one save before anything else is made of the
/// end of the input. They are taken off the queue as they are asked, so each is tried once: a list
/// the store did not take is owed again at the next play (`world_entry`). One the character holds
/// or that has no row asks nothing (`learn_taken`). When none is asked the input goes on to the
/// achievements.
fn recipes_reconciled(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.recipes_owed {
    [] -> achievements_started(state:, rules:, now:, facts:)
    recipes -> {
      let #(state, outs) =
        learn_taken(
          state: State(..state, recipes_owed: []),
          rules:,
          tradeskill_schematic2_ids: recipes,
          asking: character_ask.LearningReward,
        )
      case state.asking {
        Some(_) -> #(state, outs)
        None -> {
          let #(state, more) =
            achievements_started(state:, rules:, now:, facts:)
          #(state, list.append(outs, more))
        }
      }
    }
  }
}

/// The state with the recipes that the completed achievements among `changes` reward and the
/// character lacks added to those it is owed, each once.
fn recipes_queued(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldAchievement),
) -> State {
  let rewarded =
    achievement_earn.rewards_of(
      tables: rules.tables,
      known: state.schematics,
      changes:,
    )
  State(
    ..state,
    recipes_owed: list.unique(list.append(state.recipes_owed, rewarded)),
  )
}

/// The judging of the saved state (`achievement_stands`), then what the events of the input
/// ticked, taken after the quests, the titles and the reward recipes and before the drops. The
/// judging is a save of its own that no player asked for: a play owes it, a reward recipe that a
/// slot names owes it (the queue of recipes is drained first, so one judging holds them all), and
/// an event asks it again while its answer never came (`character.StandsAsked`). The events wait
/// for its answer, then go in one batch asked of the store as one save, so each answer sends one
/// 0x00AF. A batch that changes nothing goes on in the same step.
fn achievements_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.stands, state.achievements_owed {
    character.StandsOwed(played_filetime:), _
    | character.StandsAsked(played_filetime:), [_, ..]
    -> {
      let judged = State(..state, stands: character.StandsJudged)
      let #(judged, outs) =
        achievements_asked(
          state: judged,
          rules:,
          facts:,
          now_filetime: played_filetime,
          subjects: achievement_stands.subjects(state:, tables: rules.tables),
          kind: character_ask.JudgingAchievements,
        )
      case judged.asking {
        Some(_) -> #(
          State(..judged, stands: character.StandsAsked(played_filetime:)),
          outs,
        )
        None -> {
          let #(state, more) =
            achievements_started(state: judged, rules:, now:, facts:)
          #(state, list.append(outs, more))
        }
      }
    }
    _, [] -> path_missions_started(state:, rules:, now:, facts:)
    character.StandsJudged, [_, ..] as owed -> {
      let #(state, outs) =
        achievements_asked(
          state: State(..state, achievements_owed: []),
          rules:,
          facts:,
          now_filetime: now.filetime,
          subjects: owed,
          kind: character_ask.SavingAchievements,
        )
      case state.asking {
        Some(_) -> #(state, outs)
        None -> {
          let #(state, started) =
            path_missions_started(state:, rules:, now:, facts:)
          #(state, list.append(outs, started))
        }
      }
    }
  }
}

/// What the saved state proves, for a turn-in's save while the judging's own save has no answer
/// (`character.StandsAsked`), and nothing otherwise.
fn judged_again(
  state state: State,
  rules rules: Rules,
) -> List(achievement_earn.Subject) {
  case state.stands {
    character.StandsAsked(..) ->
      achievement_stands.subjects(state:, tables: rules.tables)
    character.StandsOwed(..) | character.StandsJudged -> []
  }
}

/// The save of the entries these subjects change, as the ask `kind` makes, or none when they
/// change nothing: those they complete are complete from `now_filetime`.
fn achievements_asked(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  now_filetime now_filetime: Int,
  subjects subjects: List(achievement_earn.Subject),
  kind kind: fn(List(store.HeldAchievement)) -> character_ask.Kind,
) -> #(State, List(Out)) {
  let earned =
    achievement_earn.earned_by(
      tables: rules.tables,
      held: state.achievements,
      subjects:,
      asker: asker_of(state:, rules:, place: facts.place),
      now_filetime:,
    )
  let #(logs, logged) = achievements_unread(state:, earned:)
  let state = State(..state, logged:)
  case earned.changes {
    [] -> #(state, logs)
    changes -> {
      let #(state, asked) =
        asks_store(
          state:,
          request: store.Achievements(store.SaveAchievements(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            changes:,
          )),
          kind: kind(changes),
        )
      #(state, list.append(logs, asked))
    }
  }
}

/// The debug line of a save the store found already stored: `earlier` says what wrote it. The
/// client may not hold it, so the answer tells it.
fn already_stored_log(named named: String, earlier earlier: String) -> Out {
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
fn not_held_log(named named: String, holder holder: String) -> Out {
  Log(
    level: LogWarning,
    text: named <> " changed nothing: " <> holder <> " holds the character",
  )
}

/// The error for a save the database refused by a constraint: `undone` says what was not done.
fn refused_log(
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

/// The store answered a save of achievements, of what events ticked or of a judging: entries
/// stored, or already stored, are written to the held list and told in one 0x00AF holding every
/// change, because the client holds only an entry this login told it. A character another login
/// holds, or an entry the database refused, changes nothing and tells nothing, and play goes on.
/// The entries told that complete an achievement naming a title the character does not own ask the
/// store for it (`achievement_earn.titles_of`, `titles_answered`); one that names a title with no
/// row is logged, once for the title. The recipes they reward are owed (`recipes_reconciled`).
fn achievements_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  changes changes: List(store.HeldAchievement),
  answer answer: store.AchievementsAnswer,
) -> #(State, List(Out)) {
  let state = State(..state, stands: character.StandsJudged)
  let named = achievement_book.save_named(changes:)
  let told = fn(logs) {
    let earned =
      State(
        ..state,
        achievements: achievement_earn.applied(
          held: state.achievements,
          changes:,
        ),
      )
    // The points a completed achievement gives are told by its tradeskill's 0x0860.
    let raised =
      talents.owed(
        book: earned.tradeskills,
        changes: [],
        achieved: changes,
        tables: rules.tables,
      )
    let #(state, written) =
      writing(
        state: recipes_queued(state: earned, rules:, changes:),
        frames: list.append(
          achievement_book.update_frames(changes:),
          profession_frames(state: earned, rules:, entries: raised),
        ),
      )
    let titled =
      achievement_earn.titles_of(
        tables: rules.tables,
        owned: state.titles,
        changes:,
      )
    let #(state, asked) =
      titles_asked(
        state:,
        rules:,
        titles: list.map(titled.grants, fn(source) { source.title_id }),
        received_unix_seconds: step.unix_seconds_of(now:),
      )
    #(state, list.flatten([logs, written, missing_title_logs(titled:), asked]))
  }
  case answer {
    store.AchievementsSaved -> told([])
    store.AchievementsAlreadyStored ->
      told([
        already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.AchievementsNotHeld -> #(state, [
      not_held_log(named:, holder: "a later login"),
    ])
    store.AchievementsRefused(constraint:) -> #(state, [
      refused_log(named:, constraint:, undone: "saved"),
    ])
  }
}

/// The warning for each title an earned achievement names that no CharacterTitle row holds.
fn missing_title_logs(titled titled: achievement_earn.Titled) -> List(Out) {
  list.map(titled.missing, fn(source) {
    Log(
      level: LogWarning,
      text: "the achievement "
        <> int.to_string(source.achievement_id)
        <> " names the title "
        <> int.to_string(source.title_id)
        <> ", which no CharacterTitle row holds; no title was granted",
    )
  })
}

/// The drops a kill owed in full gives the player: one pick of the creature's list for each item a kill
/// drops (`GameNumbers.loot_items_per_kill`), none for a creature with no list. The pick is
/// started at the end of the input (`completing`), as an ask is not the unit's event's to make.
fn loot_owed_by(
  state state: State,
  rules rules: Rules,
  credit credit: Credit,
  corpse corpse: loot_holder.Corpse,
) -> State {
  case
    creature_drop.get(lists: rules.drops, creature_id: credit.creature_id.value)
  {
    Error(Nil) -> state
    Ok(drops) ->
      State(
        ..state,
        loot_owed: list.append(
          state.loot_owed,
          list.repeat(
            character.Rolled(drops:, corpse:),
            rules.numbers.loot_items_per_kill,
          ),
        ),
      )
  }
}

/// The collect items an event owes the player (`collect_source.owed`), queued behind what
/// is owed already: each is a grant of 1 with no roll, started at the end of the input. They
/// are read from the log `log` as it was before the event, because the use that owes an item
/// is the one that remembers its object.
fn collect_owed_by(
  state state: State,
  rules rules: Rules,
  log log: quest_log.QuestLog,
  event event: objective_event.Event,
  corpse corpse: Option(loot_holder.Corpse),
) -> State {
  let owed =
    collect_source.owed(
      view: quest_log.view(log:),
      tables: rules.tables,
      items: state.items,
      holding: state.loot_holder,
      event:,
      materials: state.materials,
    )
  State(
    ..state,
    loot_owed: list.append(
      state.loot_owed,
      list.map(owed, fn(item2_id) { character.Given(item2_id:, corpse:) }),
    ),
  )
}

/// The subjects an event names, queued behind those owed already, each only when a slot, a counter
/// of one kill or a counted row (a group, a count of kills, a level or a standing) names it: the achievements that name them are ticked at the end of the
/// input (`achievements_started`), as an ask is not the unit's event's to make. A subject nothing
/// names owes nothing, so an event that names only those fires no completion.
fn achievements_owed_by(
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

/// What a zone report (the 0x63a zone change or the 0xf2 terrain load) does after the chat has
/// decided its part: the challenge entered, the zones owed, the chat's effects, then the
/// communicator calls of the zone and the path episode of the zone, when the client does not
/// hold it.
fn zone_reported(
  state state: State,
  rules rules: Rules,
  now now: Now,
  world_zone_id world_zone_id: Int,
  place place: start_place.Place,
  chat_step chat_step: #(chat.Chat, List(chat.Effect)),
) -> #(State, List(Out)) {
  let #(chat, effects) = chat_step
  let #(state, challenged) =
    challenge_entered(state:, rules:, now:, world_zone_id:)
  let #(state, outs) =
    chat_decided(
      state: zones_owed_by(state:, rules:, world_zone_id:),
      chat:,
      effects:,
    )
  let state = State(..state, reported_zone: world_zone_id)
  let #(state, rung) = writing(state:, frames: calls_due_in(state:, rules:))
  let #(state, logged) =
    path_episode_entered(state:, rules:, place:, world_zone_id:)
  #(state, list.flatten([challenged, outs, rung, logged]))
}

/// The path episode of the zone the client reported, sent with its missions' stored progress
/// when the client does not hold it, then named current (`path_log.zone_frames`).
fn path_episode_entered(
  state state: State,
  rules rules: Rules,
  place place: start_place.Place,
  world_zone_id world_zone_id: Int,
) -> #(State, List(Out)) {
  let entered =
    path_log.entry(
      tables: rules.tables,
      path: state.loaded.path,
      world_id: start_place.world_id(place),
      world_zone_id:,
      faction: state.loaded.faction_id,
      held: state.path_book.held,
      stored: state.path_book.rows,
    )
  // The client is told which episode is current only when that changes. The entry's warnings
  // are the ones its world entry has logged, so a zone report logs none.
  let named = path_log.current_episode(paths: entered)
  let told = case named == state.path_book.current {
    True -> path_log.PathLog(..entered, current: None)
    False -> entered
  }
  let book =
    path_mission.Book(
      ..state.path_book,
      held: entered.held,
      current: option.or(named, state.path_book.current),
    )
  writing(
    state: bounties_judged(state: State(..state, path_book: book), rules:),
    frames: path_log.zone_frames(paths: told),
  )
}

/// The bounties of the episodes held judged against the quests done, the progress queued with
/// the kills' and uses'. It is judged when a quest is completed, when an episode is entered, when
/// the path is changed and at an entry, so a quest done before its episode counts.
fn bounties_judged(state state: State, rules rules: Rules) -> State {
  let book =
    path_mission.bounties(
      tables: rules.tables,
      path: state.loaded.path,
      faction: state.loaded.faction_id,
      book: state.path_book,
      quest_done: quest_log.is_completed(log: state.quests, quest_id: _),
    )
  State(..state, path_book: book)
}

/// The client's 0xF3: a claim of a place of a vista, a staking claim's scout or a cache.
/// `path_mission.placed` checks it against the place the unit reports, and a claim that passes
/// is queued with the path's other progress and saved at the end of the input; one refused is
/// logged and answered with nothing, as the client changes no progress of its own.
fn path_place_claimed(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: PathPlaceRequest,
) -> #(State, List(Out)) {
  let asker = asker_of(state:, rules:, place: facts.place)
  case
    path_mission.placed(
      tables: rules.tables,
      path: state.loaded.path,
      faction: state.loaded.faction_id,
      book: state.path_book,
      claim: path_mission.Claim(
        mission_id: request.path_mission_id,
        node: request.node,
      ),
      stand: facts.place,
      dead: facts.life.dead,
      prerequisite_holds: prerequisite_held(rules:, asker:),
    )
  {
    Ok(path_book) ->
      intent_settled(
        state: State(..state, path_book:),
        seq:,
        before: [],
        frames: [],
        told: quiet,
        copied: [],
      )
    Error(refusal) ->
      intent_dropped(
        state:,
        seq:,
        text: "the claim of place "
          <> int.to_string(request.node)
          <> " of path mission "
          <> int.to_string(request.path_mission_id)
          <> " is refused: "
          <> path_mission.refusal_text(refusal:),
      )
  }
}

/// Whether a Prerequisite row holds for the asker, for the path's missions and rewards.
fn prerequisite_held(
  rules rules: Rules,
  asker asker: quest.Asker,
) -> fn(Int) -> Bool {
  fn(prerequisite_id) {
    quest.prerequisite_holds(tables: rules.tables, prerequisite_id:, asker:)
    == Ok(Nil)
  }
}

/// The kills and uses counted toward the path missions, their changed rows queued for the end
/// of the input (`path_missions_started`). Kills and uses that move no mission queue nothing,
/// so they fire no completion.
fn path_subjects_owed(
  state state: State,
  rules rules: Rules,
  subjects subjects: List(path_mission.Subject),
) -> State {
  use <- bool.guard(when: subjects == [], return: state)
  let book =
    path_mission.owing(
      tables: rules.tables,
      path: state.loaded.path,
      faction: state.loaded.faction_id,
      book: state.path_book,
      beaconed: rules.beaconed_missions,
      subjects:,
    )
  State(..state, path_book: book)
}

/// The communicator calls the server starts for a player in the zone the client last reported:
/// one 0x0757 for each row that rings in the zone or a zone above it, for a quest the log holds
/// no state of. None before the first report of the stay: the client scans its zone triggers at
/// the world load, just before the 0xf2 it sends, so a call sent earlier is read by no one.
fn calls_due_in(state state: State, rules rules: Rules) -> List(Frame) {
  case state.reported_zone {
    0 -> []
    world_zone_id ->
      communicator_call.calls_in_zone(
        tables: rules.tables,
        log: state.quests,
        world_zone_id:,
      )
      |> list.map(fn(row_id) {
        frame.Frame(
          message_id: communicator_message.message_id,
          body: bit_stream.must(
            CommunicatorMessage(row_id:, check: 1),
            communicator_message.encode,
          ),
        )
      })
  }
}

/// The calls due again after the last quest state frame (0x35C) of a step: the client drops a call
/// it cannot show and does not queue it, and runs its own quest trigger lists when it reads the
/// state, so the calls go after that frame, inside the frames of the same write (a settled
/// intent's or the character's own). One set follows the last 0x35C of a step: a marked guess,
/// as the client's trigger list runs once for the frames it has read. The calls are worked out
/// only for a step that holds such a frame.
fn calls_after_quest_state(
  state state: State,
  rules rules: Rules,
  outs outs: List(Out),
) -> List(Out) {
  case list.any(outs, fn(out) { result.is_ok(quest_state_write(out:)) }) {
    False -> outs
    True ->
      case calls_due_in(state:, rules:) {
        [] -> outs
        rung ->
          list.fold(list.reverse(outs), #([], False), fn(so_far, out) {
            let #(kept, placed) = so_far
            case placed, quest_state_write(out:) {
              False, Ok(with_frames) -> #([with_frames(rung), ..kept], True)
              _, _ -> #([out, ..kept], placed)
            }
          }).0
      }
  }
}

/// For a write of the link that holds a quest state frame (0x35C), the function that gives the
/// write with more frames at its end.
fn quest_state_write(out out: Out) -> Result(fn(List(Frame)) -> Out, Nil) {
  let when_carrying = fn(frames: List(Frame), grown: fn(List(Frame)) -> Out) {
    case
      list.any(frames, fn(sent) { sent.message_id == quest_state.message_id })
    {
      True -> Ok(grown)
      False -> Error(Nil)
    }
  }
  case out {
    ToLink(link_message.Frames(frames:)) ->
      when_carrying(frames, fn(more) {
        ToLink(link_message.Frames(frames: list.append(frames, more)))
      })
    ToLink(link_message.Settled(seq:, frames:)) ->
      when_carrying(frames, fn(more) {
        ToLink(link_message.Settled(seq:, frames: list.append(frames, more)))
      })
    ToLink(link_message.ToSelect(..))
    | ToLink(link_message.Refused(..))
    | ToLink(link_message.Ended(..))
    | ToLink(link_message.UnitNamed(..))
    | ToUnit(..)
    | Log(..)
    | Draw(..)
    | Ask(..)
    | AsksReady(..)
    | AskBy(..)
    | SaveDone(..)
    | Ends(..)
    | StopsWaiting
    | WaitsForTheStop
    | AskMap(..)
    | AskCopy(..)
    | Joins(..)
    | CancelsStayTimers
    | StartsSaveTimer
    | StartsSaveRetry(..)
    | CancelsSaveRetry
    | StartsQuestResetTimer(..)
    | StartsDailyLoginTimer(..)
    | MovesDeadline(..)
    | Chatted(..)
    | Online(..)
    | ReadFriends(..)
    | StartsFriendRound(..)
    | StartsAccountRound(..)
    | Invited(..)
    | Grouped(..)
    | Visitors(..)
    | Guilded(..)
    | Channelled(..)
    | Traded(..)
    | AsksGuildBank(..)
    | AsksGuildItem(..)
    | Listed(..)
    | RunCommand(..)
    | Goes(..)
    | LooksUpInvited(..)
    | StartsReportDeadline(..)
    | CancelsReportDeadline(..)
    | Fails(..)
    | Breaks(..) -> Error(Nil)
  }
}

/// The zones a report of the zone owes: the zone and each zone above it, up to its top zone
/// (`top_zone.chain`), none for a zone the WorldZone table holds no row of, such as zone 0.
fn zones_owed_by(
  state state: State,
  rules rules: Rules,
  world_zone_id world_zone_id: Int,
) -> State {
  achievements_owed_by(
    state:,
    rules:,
    subjects: list.map(
      top_zone.chain(tables: rules.tables, world_zone_id:),
      achievement_earn.Zone,
    ),
  )
}

/// The creature a use of the player's own owes: the one the player's own use of it (a click)
/// made. A use by an item's spell is not the use of the creature, and no other event is one.
fn used_creatures(
  event event: objective_event.Event,
) -> List(achievement_earn.Subject) {
  case own_use(event:) {
    Ok(#(target, _)) -> [
      achievement_earn.UsedCreature(target.creature_id.value),
    ]
    Error(Nil) -> []
  }
}

/// The unit a use of the player's own counts for a path mission, as `used_creatures`.
fn used_units(
  event event: objective_event.Event,
) -> List(path_mission.Subject) {
  case own_use(event:) {
    Ok(#(unit, checklist_index)) -> [
      path_mission.Used(unit:, checklist_index:),
    ]
    Error(Nil) -> []
  }
}

/// The unit and checklist index of a use of the player's own: none for a use by an item's
/// spell.
fn own_use(
  event event: objective_event.Event,
) -> Result(#(target_group.Unit, Int), Nil) {
  case event {
    objective_event.Used(target:, checklist_index:, by_item: False, ..) ->
      Ok(#(target, checklist_index))
    objective_event.Used(by_item: True, ..)
    | objective_event.TalkedTo(..)
    | objective_event.Killed(..)
    | objective_event.Cast(..) -> Error(Nil)
  }
}

/// The path missions the kills and uses of the input move, taken after the achievements and
/// before the drops: one save of their rows, with the path experience of those completed
/// (`path_gain.add`). A batch that moves none goes on to the drops in the same step.
fn path_missions_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let missions = state.path_book.owed
  let state =
    State(..state, path_book: path_mission.Book(..state.path_book, owed: []))
  case missions {
    [] -> path_rewards_started(state:, rules:, now:, facts:)
    _ -> {
      let #(path_experience, total) = case
        path_gain.add(
          tables: rules.tables,
          path: state.loaded.path,
          held: state.path_experience,
          amount: path_mission.completions(changes: missions)
            * path_mission.experience(tables: rules.tables),
        )
      {
        path_gain.Added(path_experience:, total:) -> #(
          path_experience,
          Some(total),
        )
        path_gain.AddedNothing(..) -> #(state.path_experience, None)
      }
      asks_store(
        state:,
        request: store.PathMissions(store.SavePathMissions(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          missions:,
          path_experience:,
        )),
        kind: character_ask.SavingPathMissions(
          missions:,
          path_experience:,
          total:,
        ),
      )
    }
  }
}

/// The store answered a save of path mission rows. A saved row, and one already stored (the
/// client may not hold it), is held and told: a 0x6BB for each mission, by id, then the 0x1AA
/// of the path's new total (their order is a marked guess). A save a later login holds the
/// character against, and one the database refused, tell nothing and change nothing.
fn path_missions_answered(
  state state: State,
  missions missions: List(store.HeldPathMission),
  path_experience path_experience: store.PathExperience,
  total total: Option(Int),
  answer answer: store.PathMissionsAnswer,
) -> #(State, List(Out)) {
  let named = path_mission.save_named(missions:)
  let told = fn(logs) {
    let book = state.path_book
    let #(state, written) =
      writing(
        state: State(
          ..state,
          path_book: path_mission.Book(
            ..book,
            rows: path_mission.applied(rows: book.rows, changes: missions),
          ),
          path_experience:,
          path_rewards: case path_mission.completions(changes: missions) {
            0 -> state.path_rewards
            _ -> path_reward.to_look(owing: state.path_rewards)
          },
        ),
        frames: list.append(
          list.map(missions, fn(row) {
            path_log.update_frame(progress: path_log.progress_of(row:))
          }),
          case total {
            Some(total) -> [character_frame.path_experience_frame(total:)]
            None -> []
          },
        ),
      )
    #(state, list.append(logs, written))
  }
  case answer {
    store.PathRewardPaid(..) ->
      panic as "a save of path missions is not answered as a paid reward"
    store.PathMissionsSaved -> told([])
    store.PathMissionsAlreadyStored ->
      told([
        already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.PathMissionsNotHeld -> #(state, [
      not_held_log(named:, holder: "a later login"),
    ])
    store.PathMissionsRefused(constraint:) -> #(state, [
      refused_log(named:, constraint:, undone: "saved"),
    ])
  }
}

/// The reason a path reward's item is shown for (Item.CodeEnumItemUpdateReason 11,
/// PathReward).
const path_reward_reason = 11

/// What the path owes the character, worked out when there is a reason (`path_reward.looks`),
/// after the path mission save and before the drops: the titles are queued with the others, and
/// the first item that has room is asked of the store. One item is asked at a time, and its
/// answer looks again. When no owed item has room the client is told the bags are full, once,
/// and the items are tried again when what the character holds changes.
fn path_rewards_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(
    when: !path_reward.looks(owing: state.path_rewards, items: state.items),
    return: fn() { loot_started(state:, rules:, now:, facts:) },
  )
  let due =
    path_reward.due(
      tables: rules.tables,
      experience: state.path_experience,
      rows: state.path_book.rows,
      faction: state.loaded.faction_id,
      paid: state.path_rewards.paid,
      owned: state.titles,
      holds: prerequisite_held(
        rules:,
        asker: asker_of(state:, rules:, place: facts.place),
      ),
    )
  let titles_owed = list.unique(list.append(state.titles_owed, due.titles))
  let state =
    State(
      ..state,
      titles_owed:,
      path_rewards: path_reward.looked(owing: state.path_rewards),
    )
  use <- bool.lazy_guard(when: due.items == [], return: fn() {
    loot_started(state:, rules:, now:, facts:)
  })
  case inventory.size(items: state.items, tables: rules.tables) {
    Error(why) -> bags_not_read(state:, named: "the path's rewards", why:)
    Ok(size) ->
      case
        path_reward.first_fit(
          tables: rules.tables,
          rewards: due.items,
          items: state.items,
          size:,
          unix_ms: step.unix_milliseconds(now:),
        )
      {
        Ok(#(reward, placed)) ->
          asks_store(
            state: State(
              ..state,
              path_rewards: path_reward.offered(owing: state.path_rewards),
            ),
            request: store.PathMissions(store.ClaimPathReward(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              path_reward_id: reward.path_reward_id,
              placed:,
            )),
            kind: character_ask.ClaimingPathReward(
              path_reward_id: reward.path_reward_id,
              grow: placed.grow,
            ),
          )
        Error(failures) ->
          path_rewards_kept(state:, rules:, now:, facts:, failures:)
      }
  }
}

/// No owed item could be placed: an item the tables do not read is logged as an error, and
/// full bags are remembered with what they hold and told once.
fn path_rewards_kept(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  failures failures: List(#(path_reward.ItemReward, item_placement.Failure)),
) -> #(State, List(Out)) {
  let unread =
    list.filter_map(failures, fn(one) {
      case one.1 {
        item_placement.Unread(text:) ->
          Ok(Log(
            level: LogError,
            text: "path reward "
              <> int.to_string({ one.0 }.path_reward_id)
              <> ": the item is not read: "
              <> text,
          ))
        item_placement.NoRoom -> Error(Nil)
      }
    })
  let full = list.any(failures, fn(one) { one.1 == item_placement.NoRoom })
  let #(state, told) = case full {
    False -> #(state, [])
    True -> {
      let #(path_rewards, untold) =
        path_reward.full(owing: state.path_rewards, items: state.items)
      let kept = State(..state, path_rewards:)
      case untold {
        False -> #(kept, [])
        True ->
          writing(state: kept, frames: [
            character_frame.generic_error_frame(code: inventory.inventory_full),
          ])
      }
    }
  }
  let #(state, started) = loot_started(state:, rules:, now:, facts:)
  #(state, list.flatten([unread, told, started]))
}

/// The store answered the claim of a path reward's item. Paid: the item joins the bags and the
/// client is told it, and the next owed one is looked for. A ledger that held the row already
/// has an item the bags held here lack, and a claim not held means a later login or a stack not
/// as held, so both end the connection and the next play loads the bags anew. A claim the
/// database refused changed nothing: play goes on and it is owed again at the next play.
fn path_reward_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  path_reward_id path_reward_id: Int,
  grow grow: List(store.StackGrowth),
  answer answer: store.PathMissionsAnswer,
) -> #(State, List(Out)) {
  let named = "the claim of path reward " <> int.to_string(path_reward_id)
  case answer {
    store.PathRewardPaid(made:) ->
      claim_saved(
        state: State(
          ..state,
          path_rewards: path_reward.paid(
            owing: state.path_rewards,
            path_reward_id:,
          ),
        ),
        now:,
        seq: None,
        grow:,
        made:,
        frames: item_frame.placed_frames(
          tables: rules.tables,
          made:,
          grow:,
          now_unix_ms: step.unix_milliseconds(now:),
          reason: path_reward_reason,
        ),
      )
    store.PathMissionsAlreadyStored -> #(state, [
      Ends(
        level: LogWarning,
        text: named
          <> ": an earlier claim made the item, and the bags held here lack it",
      ),
    ])
    store.PathMissionsNotHeld -> #(state, [
      Ends(
        level: LogWarning,
        text: named
          <> ": a later login holds the character, or a stack is not as the server held it",
      ),
    ])
    store.PathMissionsRefused(constraint:) -> #(state, [
      refused_log(named:, constraint:, undone: "given"),
    ])
    store.PathMissionsSaved ->
      panic as "a path reward's claim is not answered as a save of path missions"
  }
}

/// The first owed item is started. A drop asks the host for the entropy its pick takes, with
/// the facts the unit gave at this end of input. A collect item is asked of the bags at once,
/// when an open objective is still short of it; an item the bags filled meanwhile is not given.
fn loot_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.loot_owed {
    [] -> #(state, [])
    [character.Rolled(drops:, corpse:), ..rest] ->
      draws_or(
        state: State(..state, loot_owed: rest),
        count: creature_drop.pick_bytes,
        waiting: character.WaitingLoot(drops:, corpse:, facts:),
        otherwise: fn(state) { #(state, []) },
      )
    [character.Given(item2_id:, corpse:), ..rest] -> {
      let state = State(..state, loot_owed: rest)
      case
        collect_source.short(
          view: quest_log.view(log: state.quests),
          tables: rules.tables,
          items: state.items,
          holding: state.loot_holder,
          item: item2_id,
          materials: state.materials,
        )
      {
        True ->
          case corpse {
            Some(corpse) ->
              loot_held(
                state:,
                rules:,
                now:,
                corpse:,
                item2_id:,
                count: 1,
                facts:,
              )
            None ->
              loot_granted(state:, rules:, now:, item2_id:, count: 1, facts:)
          }
        False -> loot_started(state:, rules:, now:, facts:)
      }
    }
    [character.Tool(item2_id:), ..rest] -> {
      let state = State(..state, loot_owed: rest)
      case tool_grant.held(items: state.items, item2_id:) {
        True -> loot_started(state:, rules:, now:, facts:)
        False ->
          given(
            state:,
            rules:,
            now:,
            facts:,
            item2_id:,
            count: 1,
            logged_as: "a talk gives the gathering tool Item2 "
              <> int.to_string(item2_id.value),
          )
      }
    }
    [character.Taking(loot_id:), ..rest] ->
      loot_take_started(
        state: State(..state, loot_owed: rest),
        rules:,
        now:,
        facts:,
        loot_id:,
      )
  }
}

/// The client's 0x014F: a take the client's checks would not have sent is logged and settled
/// (`loot_take.clicked`); one that holds owes the take of the drop, which the end of the input
/// starts (`loot_take_started`) once nothing else is out.
fn loot_take_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  take take: TakeLoot,
) -> #(State, List(Out)) {
  case
    loot_take.clicked(
      holder: state.loot_holder,
      take:,
      dead: facts.life.dead,
      player: standing_of(state:, place: facts.place),
      tables: rules.tables,
    )
  {
    Ok(drop) -> loot_taking_owed(state:, seq:, loot_ids: [drop.loot_id])
    Error(refusal) ->
      intent_settled(
        state:,
        seq:,
        before: [
          Log(
            level: case loot_take.expected(refusal:) {
              True -> LogDebug
              False -> LogWarning
            },
            text: "the take of loot "
              <> int.to_string(take.loot_id)
              <> " was refused: "
              <> loot_take.describe(refusal:),
          ),
        ],
        frames: [],
        told: quiet,
        copied: [],
      )
  }
}

/// The client's 0x01AD: the takes of every drop in reach, in loot id order
/// (`loot_take.vacuumed`).
fn loot_vacuum_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  loot_taking_owed(
    state:,
    seq:,
    loot_ids: loot_take.vacuumed(
      holder: state.loot_holder,
      dead: facts.life.dead,
      player: standing_of(state:, place: facts.place),
      tables: rules.tables,
    ),
  )
}

/// The takes owed for the loot ids, but for any the character already owes or has out, and the
/// intent settled: the drops stay in the holder until the store has saved each take.
fn loot_taking_owed(
  state state: State,
  seq seq: Int,
  loot_ids loot_ids: List(Int),
) -> #(State, List(Out)) {
  let new_ids =
    list.filter(loot_ids, fn(loot_id) { !loot_taking(state:, loot_id:) })
  intent_settled(
    state: State(
      ..state,
      loot_owed: list.append(
        state.loot_owed,
        list.map(new_ids, fn(loot_id) { character.Taking(loot_id:) }),
      ),
    ),
    seq:,
    before: [],
    frames: [],
    told: quiet,
    copied: [],
  )
}

/// Whether the take of the loot id is owed, being rolled or out with the store.
fn loot_taking(state state: State, loot_id loot_id: Int) -> Bool {
  let item_take = vendor_purchase.Taking(loot_id:)
  list.contains(state.loot_owed, character.Taking(loot_id:))
  || case state.asking {
    Some(character_ask.Buying(purchase:, ..)) -> purchase.kind == item_take
    Some(character_ask.TakingCash(loot_id: asked, ..)) -> asked == loot_id
    Some(_) | None -> False
  }
  || case state.rolling {
    Some(character.Rolling(
      waiting: character.WaitingPurchase(purchase:, ..),
      ..,
    )) -> purchase.kind == item_take
    Some(_) | None -> False
  }
}

/// The take of a drop the player asked for is started: a drop the holder no longer holds (its
/// corpse ran out meanwhile) goes on to the next owed item; cash asks the store to set the
/// currency, and an item asks for the stack as a purchase of no cost (`vendor_purchase.taking`).
/// A bag with no room keeps the drop in the holder and goes on to the next owed item.
fn loot_take_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  loot_id loot_id: Int,
) -> #(State, List(Out)) {
  case loot_holder.find(holder: state.loot_holder, loot_id:) {
    Error(Nil) -> loot_started(state:, rules:, now:, facts:)
    Ok(drop) if drop.loot_type == loot_holder.CashLoot -> {
      let currency_type_id = drop.item2_id.value
      let held = currency.held(currencies: state.currencies, currency_type_id:)
      asks_store(
        state:,
        request: store.Items(store.SetCurrency(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          currency_type_id:,
          held:,
          after: currency.added(
            held:,
            paid: drop.count,
            cap: currency.cap(tables: rules.tables, currency_type_id:),
          ),
        )),
        kind: character_ask.TakingCash(
          loot_id:,
          currency_type_id:,
          held:,
          looter_unit_id: facts.own_unit_id,
        ),
      )
    }
    Ok(drop) -> {
      let taken =
        vendor_purchase.taking(
          loot_id:,
          item2_id: drop.item2_id,
          count: drop.count,
          materials: state.materials,
          items: state.items,
          currencies: state.currencies,
          tables: rules.tables,
          now_unix_ms: step.unix_milliseconds(now:),
          logged: state.logged,
        )
      let #(state, outs) =
        purchase_decided(state:, rules:, facts:, seq: None, before: [], taken:)
      // A refusal the rule cannot decide ends the connection, which `purchase_decided` wrote, so
      // only a refusal with effects goes on to the next owed take.
      let refused =
        taken
        |> result.map(vendor_purchase.is_refused)
        |> result.unwrap(or: False)
      case refused {
        True -> {
          let #(state, more) = loot_started(state:, rules:, now:, facts:)
          #(state, list.append(outs, more))
        }
        False -> #(state, outs)
      }
    }
  }
}

/// The drop of the loot id has left the holder, a take that the store saved: the 0x08A5 that
/// tells the client the looter took it, and the move of the holder's timer. A drop the holder
/// no longer held (its corpse ran out while the store was asked) tells the client nothing.
fn loot_left_holder(
  state state: State,
  now now: Now,
  loot_id loot_id: Int,
  looter_unit_id looter_unit_id: Int,
) -> #(State, List(Frame), List(Out)) {
  case loot_holder.find(holder: state.loot_holder, loot_id:) {
    Error(Nil) -> #(state, [], [])
    Ok(drop) -> {
      let #(holder, moves) =
        loot_holder.without(
          holder: state.loot_holder,
          loot_id:,
          now_ms: now.monotonic_ms,
        )
      #(
        State(..state, loot_holder: holder),
        [loot_holder.taken_frame(drop:, looter_unit_id:)],
        list.map(moves, fn(move) { MovesDeadline(timer: OfLoot, move:) }),
      )
    }
  }
}

/// The store answered the set of a currency for a take of cash: the total the answer holds, the
/// client's frames and the answer to the looter, and the drop out of the holder; or the failure
/// logged once and the drop kept.
fn cash_taken_answered(
  state state: State,
  now now: Now,
  loot_id loot_id: Int,
  currency_type_id currency_type_id: Int,
  held held: Int,
  looter_unit_id looter_unit_id: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let what = "the take of the cash of loot " <> int.to_string(loot_id)
  case answer {
    store.CurrencySet(amount:) -> {
      let state =
        State(
          ..state,
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id:,
            total: amount,
          ),
        )
      let #(state, taken, moves) =
        loot_left_holder(state:, now:, loot_id:, looter_unit_id:)
      let #(state, written) =
        writing(
          state:,
          frames: list.append(
            currency.total_frames(
              currency_type_id:,
              before: held,
              total: amount,
            ),
            taken,
          ),
        )
      #(state, list.append(written, moves))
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
    | store.DailyLoginAlreadyClaimed(..) as answer ->
      currency_set_missed(state:, what:, answer:)
  }
}

/// The answer of a currency set that did not set it: the failure logged once and the state
/// kept. The caller handles `CurrencySet`; any other answer is one the set did not ask for.
fn currency_set_missed(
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

/// The host drew the entropy of a drop's pick: the item is the pick of the list's items that
/// this player may be given now (`collect_source.rollable`, and `quest_start_item.allows` for the
/// player's faction as the loaded character holds it), and the bags are asked to hold
/// `GameNumbers.loot_stack_count` of it. A list with none left drops nothing.
fn loot_drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  drops drops: DropList,
  corpse corpse: loot_holder.Corpse,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let state = State(..state, rolling: None)
  let view = quest_log.view(log: state.quests)
  let keep = fn(item) {
    collect_source.rollable(
      view:,
      tables: rules.tables,
      items: state.items,
      holding: state.loot_holder,
      item: Item2Id(item),
      materials: state.materials,
    )
    && quest_start_item.allows(
      tables: rules.tables,
      faction: state.loaded.faction_id,
      item: Item2Id(item),
    )
  }
  case creature_drop.only(list: drops, keep:) {
    Some(rollable_drops) ->
      loot_held(
        state:,
        rules:,
        now:,
        corpse:,
        item2_id: Item2Id(creature_drop.pick(list: rollable_drops, entropy:)),
        count: rules.numbers.loot_stack_count,
        facts:,
      )
    None -> loot_started(state:, rules:, now:, facts:)
  }
}

/// The drop of `count` of the item is put in the holder at the corpse it came from, and the
/// client is sent it; the bags are not asked, a full bag included. The next owed item goes on
/// at once, as the holder asks nothing.
fn loot_held(
  state state: State,
  rules rules: Rules,
  now now: Now,
  corpse corpse: loot_holder.Corpse,
  item2_id item2_id: Item2Id,
  count count: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let loot_holder.Held(holder:, frames:, moves:) =
    loot_holder.hold(
      holder: state.loot_holder,
      corpse:,
      item2_id:,
      count:,
      look: pinata_look.choose(
        tables: rules.tables,
        loot: pinata_look.Item(item2_id:),
      ),
      now_ms: now.monotonic_ms,
    )
  let #(state, written) =
    writing(state: State(..state, loot_holder: holder), frames:)
  let #(state, next) = loot_started(state:, rules:, now:, facts:)
  #(
    state,
    list.flatten([
      written,
      list.map(moves, fn(move) { MovesDeadline(timer: OfLoot, move:) }),
      next,
    ]),
  )
}

/// The bags are asked to hold `count` of the item, as for a purchase of no cost. A bag with no
/// room loses the item with one log line. Only an item a use gave comes here: a kill's drops
/// go to the holder.
fn loot_granted(
  state state: State,
  rules rules: Rules,
  now now: Now,
  item2_id item2_id: Item2Id,
  count count: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  purchase_decided(
    state:,
    rules:,
    facts:,
    seq: None,
    before: [],
    taken: vendor_purchase.looted(
      item2_id:,
      count:,
      materials: state.materials,
      items: state.items,
      currencies: state.currencies,
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    ),
  )
}

/// An accepted turn-in: the effects before it are written, the entropy its rewards need is
/// drawn by the host, and then the store is asked.
fn start_turn_in(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  effects effects: List(vendor_trade.Effect),
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
) -> #(State, List(Out)) {
  let #(logs, frames) = trade_effects(effects:)
  let #(state, written) = writing(state:, frames:)
  let count = quest_turn_in.entropy_needed(turn_in:, tables: rules.tables)
  let #(state, next) =
    draws_or(
      state:,
      count:,
      waiting: character.WaitingTurnIn(turn_in:, facts:, seq:),
      otherwise: fn(state) {
        ask_turn_in(state:, rules:, now:, turn_in:, facts:, seq:, entropy: <<>>)
      },
    )
  #(state, list.flatten([logs, written, next]))
}

/// The host is asked for the `count` values of its stream that `waiting` needs; with none needed
/// `otherwise` goes on at once.
fn draws_or(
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
      ask_turn_in(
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
    )) -> loot_drawn(state:, rules:, now:, drops:, corpse:, facts:, entropy:)
    Some(character.Rolling(
      waiting: character.WaitingPurchase(purchase:, facts:, seq:),
      ..,
    )) ->
      ask_purchase(
        state: State(..state, rolling: None),
        rules:,
        purchase:,
        facts:,
        seq:,
        entropy:,
      )
    Some(character.Rolling(waiting: character.WaitingBagOpen(bag:, drops:), ..)) ->
      bag_drawn(
        state: State(..state, rolling: None),
        rules:,
        now:,
        bag:,
        drops:,
        entropy:,
      )
    Some(character.Rolling(waiting: character.WaitingRoll(realm:, range:), ..)) ->
      roll_drawn(state: State(..state, rolling: None), realm:, range:, entropy:)
    Some(character.Rolling(
      waiting: character.WaitingAdditive(addition:, seq:),
      ..,
    )) ->
      additive_drawn(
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
      circuit_start_drawn(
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
      circuit_rolled(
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
      rune_slot_drawn(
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
      gather_drawn(
        state: State(..state, rolling: None),
        rules:,
        now:,
        gathered:,
        facts:,
        entropy:,
      )
  }
}

/// The player's flight purchase or shuttle request: a request the client would not send is
/// logged at the warning level and dropped, a player who cannot pay at the information level, and
/// an accepted one asks the store to set the credits to what is left after the fare.
fn flight_purchased(
  state state: State,
  rules rules: Rules,
  request request: FlightPurchaseRequest,
) -> #(State, List(Out)) {
  let faction = faction_of(state:)
  let credits = currency.credits(currencies: state.currencies)
  case
    flight_purchase.decide(
      tables: rules.tables,
      route_ids: request.route_ids,
      faction:,
      level: state.loaded.level,
      held: state.taxi_nodes,
      credits:,
    )
  {
    Error(flight_purchase.CannotPay(..) as refusal) -> #(state, [
      Log(level: LogInfo, text: flight_purchase.describe(refusal:)),
    ])
    Error(refusal) -> #(state, [
      Log(level: LogWarning, text: flight_purchase.describe(refusal:)),
    ])
    Ok(flight_purchase.Ride(route_ids:, fare:)) ->
      asks_store(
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
          for: character_ask.Flight(route_ids:),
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
fn rapid_transport_taken(
  state state: State,
  rules rules: Rules,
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
        writing(state:, frames: [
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
      asks_store(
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

/// The store answered the set of the credits for a fare: the total the answer holds, written to
/// the client, then the gap of a flight's ride logged or the player moved to the rapid
/// transport's place; or the failure logged once, the credits kept and nobody moved.
fn fare_paid_answered(
  state state: State,
  fare fare: Int,
  for for: character_ask.FareFor,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let what = case for {
    character_ask.Flight(route_ids:) ->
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
      let #(state, written) =
        writing(state:, frames: [
          currency.changed_frame(
            currency_type_id: currency.credits_type,
            total: amount,
          ),
        ])
      case for {
        character_ask.Flight(..) -> #(
          state,
          list.append(written, [
            Log(level: LogInfo, text: flight_purchase.ride_gap),
          ]),
        )
        character_ask.RapidTransport(place:, health:) -> {
          let #(state, moved) =
            ordered_to(state:, place:, health:, kind: character_message.Ordered)
          #(state, list.append(written, moved))
        }
      }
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
    | store.DailyLoginAlreadyClaimed(..) as answer ->
      currency_set_missed(state:, what:, answer:)
  }
}

/// The player's random roll: a request the client would not send is logged and dropped, and any
/// other asks the host for one word of its stream, which `roll_drawn` turns into the number.
fn roll_requested(
  state state: State,
  request request: RandomRollRequest,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  case roll.range(request:) {
    Error(refusal) -> #(state, [
      Log(level: LogWarning, text: roll.describe(refusal:)),
    ])
    Ok(range) ->
      draws_or(
        state:,
        count: random.word_bytes,
        waiting: character.WaitingRoll(realm: own_realm, range:),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

/// The host drew the word of a random roll: the roller's own result is written, under the
/// character's own realm and id whatever identity the request held.
fn roll_drawn(
  state state: State,
  realm realm: Int,
  range range: roll.Range,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  writing(state, [
    roll.frame(
      realm:,
      character_id: store.character_id_number(id: state.character_id),
      range:,
      result: roll.result(range:, word: random.first_word(bytes: entropy)),
    ),
  ])
}

/// The store is asked to save the turn-in with the place the facts hold: the entropy rolls its
/// rewards, the save is numbered, and what it writes is the newest place saved.
fn ask_turn_in(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let turn_in = quest_turn_in.rolled(turn_in:, tables: rules.tables, entropy:)
  let earned = achievements_earned(state:, rules:, now:, turn_in:, facts:)
  let turn_in = quest_turn_in.TurnIn(..turn_in, achievements: earned.changes)
  let #(saves, save_sequence) = character.next_save(saves: state.saves)
  let saves = character.forget_acknowledged(saves:)
  let health = Some(facts.life.saved_health)
  let request =
    quest_turn_in.request(
      turn_in:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      save_sequence:,
      saved_at_unix_ms: step.unix_milliseconds(now:),
      place: facts.place,
      return_place: saves.return_place,
      copy: character.copy_beside(saves:, place: facts.place),
      health:,
      path_experience: state.path_experience,
      quests: quest_log.rows(log: turn_in.log, now_ms: now.monotonic_ms),
      action_sets: limited_action_set.rows(saved: state.action_sets),
      wear: wear.to_save(tables: rules.tables, items: state.items),
    )
  let kind = character_ask.TurningIn(turn_in:, facts:, seq:)
  let #(logs, logged) = achievements_unread(state:, earned:)
  #(
    State(
      ..state,
      saves:,
      asking: Some(kind),
      report: Some(written_report(state:, place: facts.place, health:)),
      logged:,
    ),
    list.append(logs, [Ask(request:, kind:)]),
  )
}

/// The achievements the turn-in's completion ticks and counts: the type 6 slots of the quest, the
/// quest counts of types 3 and 45, the type 54 rows of a level it raises to, the type 42 rows of
/// each standing it gains and the type 37 rows of the tiers its tradeskill experience reaches,
/// for the character as the turn-in leaves it: the log with the quest Completed, the level the
/// experience reaches and the tradeskills, which a count or a prerequisite of an achievement
/// reads (the character's other facts are those it asked with).
fn achievements_earned(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  facts facts: unit_facts.Facts,
) -> achievement_earn.Earned {
  let after =
    State(
      ..state,
      quests: turn_in.log,
      loaded: store.Character(
        ..state.loaded,
        level: turn_in.credited.progress.level,
      ),
      tradeskills: tradeskill_book.applied(
        book: state.tradeskills,
        changes: turn_in.tradeskills,
      ),
    )
  let level = turn_in.credited.progress.level
  let reached = case level > state.loaded.level {
    True -> [achievement_earn.LevelReached(level:)]
    False -> []
  }
  let standings = standings_reached(turn_in.gains)
  achievement_earn.earned_by(
    tables: rules.tables,
    held: state.achievements,
    subjects: list.append(
      case turn_in.source {
        quest_turn_in.OfQuest(quest_id:) -> [
          achievement_earn.Quest(quest_id:),
          ..contracts_of(quest_id:, tables: rules.tables)
        ]
        quest_turn_in.OfEvent(event_id:) -> [
          achievement_earn.EventWon(public_event_id: event_id.value),
        ]
      },
      list.flatten([
        reached,
        standings,
        achievement_stands.tiers_reached(
          book: after.tradeskills,
          changes: turn_in.tradeskills,
          tables: rules.tables,
        ),
        judged_again(state: after, rules:),
      ]),
    ),
    asker: asker_of(state: after, rules:, place: facts.place),
    now_filetime: now.filetime,
  )
}

/// The contract a turned-in quest is, when it is one, by the quality and the type of its
/// PeriodicQuestGroup, 0 for a group the tables do not hold.
fn contracts_of(
  quest_id quest_id: Int,
  tables tables: table_store.Tables,
) -> List(achievement_earn.Subject) {
  case quest2.get(tables:, id: Quest2Id(quest_id)) {
    Error(Nil) -> []
    Ok(quest) -> {
      use <- bool.guard(when: !quest_row.is_contract(quest:), return: [])
      let #(quality, contract_type) = case
        periodic_quest_group.get(
          tables:,
          id: quest2.periodic_quest_group_id(quest),
        )
      {
        Ok(group) -> #(group.contract_quality_enum, group.contract_type_enum)
        Error(Nil) -> #(0, 0)
      }
      [achievement_earn.ContractCompleted(quality:, contract_type:)]
    }
  }
}

/// A log line for each tick the gate held back because it could not read a prerequisite: a
/// warning the first time its prerequisite is met on the connection, a debug line after.
fn achievements_unread(
  state state: State,
  earned earned: achievement_earn.Earned,
) -> #(List(Out), Set(String)) {
  list.fold(earned.unread, #([], state.logged), fn(so_far, unread) {
    let #(logs, logged) = so_far
    let #(level, logged) =
      interaction.log_level(
        key: "achievement prerequisite "
          <> int.to_string(unread.prerequisite_id),
        logged:,
      )
    #(
      list.append(logs, [Log(level:, text: achievement_earn.describe(unread:))]),
      logged,
    )
  })
}

/// The report a save writes as the newest the character holds: a later fallback never writes a
/// place or health older than one already saved. Its revision is the newest report taken, so a
/// report the unit makes after it is above it.
fn written_report(
  state state: State,
  place place: start_place.Place,
  health health: Option(Int),
) -> unit_report.Report {
  unit_report.Report(
    revision: case state.report {
      Some(held) -> held.revision
      None -> 0
    },
    place:,
    health:,
  )
}

/// The store answered the turn-in. Saved: the items and credits and the log it leaves, the
/// rewards' frames, the experience, then 0x919 and the quest's state, the tutorial's next quest,
/// and what the reward items opened; the client's intent, if one asked, is settled last. Not
/// saved: a line, nothing changes, and the intent is settled at once.
fn turn_in_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  // What a saved turn-in leaves, which its 0x0860s tell and the state then holds.
  let tradeskills =
    tradeskill_book.applied(
      book: state.tradeskills,
      changes: turn_in.tradeskills,
    )
  let achievements =
    achievement_earn.applied(
      held: state.achievements,
      changes: turn_in.achievements,
    )
  case
    quest_turn_in.answered(
      tables: rules.tables,
      turn_in:,
      items: state.items,
      currencies: state.currencies,
      account_currencies: state.account_currencies,
      tradeskills:,
      talents: talents.of(
        achievements:,
        picks: state.talent_picks,
        tables: rules.tables,
      ),
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    quest_turn_in.NotSaved(effects:) -> {
      let #(logs, frames) = trade_effects(effects:)
      settled_or_written(
        state:,
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    }
    quest_turn_in.Saved(
      items:,
      currencies:,
      account_currencies:,
      rewards:,
      then:,
    ) -> {
      let before = state.quests
      let held_before = state.items
      let state =
        State(
          ..state,
          items:,
          currencies:,
          account_currencies:,
          achievements:,
          // Its save held the judged rows too when the judging's own had no answer.
          stands: case state.stands {
            character.StandsOwed(..) as owed -> owed
            character.StandsAsked(..) | character.StandsJudged ->
              character.StandsJudged
          },
          standings: reputation_standing.gained(
            standings: state.standings,
            gains: turn_in.gains,
          ),
          tradeskills:,
          quests: turn_in.log,
          reward_tracks: case turn_in.track_points {
            Some(store.RewardTrackPoints(held:, after:)) ->
              with_reward_track(
                tracks: state.reward_tracks,
                row: store.HeldRewardTrack(..held, points: after),
              )
            None -> state.reward_tracks
          },
        )
      let #(state, joined) = case turn_in.tradeskills {
        [] -> #(state, False)
        _ -> auto_recipes_joined(state:, rules:)
      }
      // The turn-in saved its achievements, so what they name is owed: the titles and the
      // recipes are asked of the store at the end of the input.
      let titled =
        achievement_earn.titles_of(
          tables: rules.tables,
          owned: state.titles,
          changes: turn_in.achievements,
        )
      let state =
        State(
          ..recipes_queued(state:, rules:, changes: turn_in.achievements),
          titles_owed: list.unique(list.append(
            state.titles_owed,
            list.map(titled.grants, fn(source) { source.title_id }),
          )),
        )
      // A quest the turn-in completed may be a column of a bounty.
      let state = bounties_judged(state:, rules:)
      let #(state, items_out, items_wait) = case
        items != held_before || joined
      {
        True -> items_copied(state:, items:, before: [])
        False -> #(state, [], [])
      }
      let #(reward_logs, reward_frames) = trade_effects(effects: rewards)
      let #(state, rewarded) = writing(state:, frames: reward_frames)
      let #(state, experienced) =
        gained(state:, rules:, now:, credited: turn_in.credited, told: None)
      let #(state, geared, gear_waits) = gear_copied(state:, rules:)
      let #(then_logs, then_frames) = trade_effects(effects: then)
      let #(state, after) = writing(state:, frames: then_frames)
      let #(state, next_frames) =
        next_tutorial_quest(state:, rules:, now:, turn_in:)
      let #(state, next) = writing(state:, frames: next_frames)
      let #(state, settled) = settled_by(state:, rules:, now:, facts:)
      let moves =
        deadline_timer.moved(
          before: quest_log.next_deadline(log: before),
          after: quest_log.next_deadline(log: state.quests),
          now_ms: now.monotonic_ms,
        )
      let #(state, finished) =
        settled_or_written(
          state:,
          seq:,
          before: [],
          frames: settled.frames,
          told: Told(
            ..settled,
            frames: [],
            moves: list.append(moves, settled.moves),
          ),
          copied: list.append(items_wait, gear_waits),
        )
      #(
        state,
        list.flatten([
          missing_title_logs(titled:),
          items_out,
          reward_logs,
          rewarded,
          experienced,
          geared,
          then_logs,
          after,
          next,
          finished,
          items_timer(before: held_before, after: items, now:),
        ]),
      )
    }
  }
}

/// The frames of the next tutorial quest, with the log that holds it, when the completed quest is
/// one of the tutorial chain and the log holds the quest due next (`tutorial.grant`).
fn next_tutorial_quest(
  state state: State,
  rules rules: Rules,
  now now: Now,
  turn_in turn_in: quest_turn_in.TurnIn,
) -> #(State, List(Frame)) {
  let chain = rules.quests.tutorial_chain
  let chained = case turn_in.source {
    quest_turn_in.OfQuest(quest_id:) ->
      tutorial.is_chain_quest(chain:, quest_id:)
    quest_turn_in.OfEvent(..) -> False
  }
  let granted = case chained {
    True ->
      tutorial.grant(
        chain:,
        log: state.quests,
        faction_id: state.loaded.faction_id,
        tables: rules.tables,
        now_ms: now.monotonic_ms,
      )
    False -> None
  }
  case granted {
    Some(tutorial.Granted(log:, frame:)) -> #(State(..state, quests: log), [
      frame,
    ])
    None -> #(state, [])
  }
}

/// The end of a turn-in's answer: the intent that asked is settled with the frames the answer
/// left after the unit's burst, and one with no intent (a server's completion) writes them.
fn settled_or_written(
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

// ---- the held items: moves, buys, sales, a currency set, the items that run out ----

/// What the values world entry sent in 0x92C allow of the held items, with the realm bank as
/// wide as the account's entitlements make it.
fn allowances_of(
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
fn entitlement_counts(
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
/// their wearer with as well, with the account's entitlement counts added for type 273.
fn wearer_of(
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
  |> wearer.with_collected(collected: state.collected)
}

/// The ask the character makes of the store for `kind`: the state records the kind it is
/// asking as, and nothing else follows until the answer.
fn asks_store(
  state state: State,
  request request: store.Request,
  kind kind: character_ask.Kind,
) -> #(State, List(Out)) {
  #(State(..state, asking: Some(kind)), [Ask(request:, kind:)])
}

/// The log lines and the frames of the inventory rule's effects, in order.
fn inventory_effects(
  effects effects: List(inventory.Effect),
) -> #(List(Out), List(Frame)) {
  trade_effects(
    effects: list.map(effects, fn(effect) {
      case effect {
        inventory.Send(frame:) -> vendor_trade.Send(frame:)
        inventory.Log(level:, text:) -> vendor_trade.Log(level:, text:)
      }
    }),
  )
}

/// The client's 0x0182, 0x017D, 0x0149 or 0x00B6: a refusal is answered at once, an accepted
/// change asks the store, and the intent stays unsettled until the answer.
fn moved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: inventory.Asked,
) -> #(State, List(Out)) {
  let tables = rules.tables
  let named = case asked {
    inventory.MoveRequested(request:) ->
      list.append(
        guid_at(state:, place: request.from),
        guid_at(state:, place: request.to),
      )
    inventory.SplitRequested(request:) -> [request.item_guid]
    inventory.DeleteRequested(request:) -> guid_at(state:, place: request.place)
    inventory.BankMoveRequested(request:) -> [request.item_guid]
  }
  use <- unless_offered(state:, guids: named, refused: fn(guid) {
    intent_refused(state:, seq:, frame: busy_frame(guid))
  })
  case
    inventory.take(
      items: state.items,
      life: facts.life,
      tables:,
      wearer: wearer_of(state:, rules:, place: facts.place),
      allowed: allowances_of(state:, rules:),
      bank: interaction.bank_held(
        window: state.window,
        player: standing_of(state:, place: facts.place),
        facts:,
        tables:,
      ),
      now_unix_ms: step.unix_milliseconds(now:),
      asked:,
    )
  {
    Ok(inventory.Refused(effects:)) -> {
      let #(logs, frames) = inventory_effects(effects:)
      intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    }
    Ok(inventory.Asks(moving:)) ->
      asks_store(
        state:,
        request: inventory.request(
          moving:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.MovingItem(moving:, facts:, seq: Some(seq)),
      )
    Error(refusal) -> #(state, [Breaks(text: inventory.describe(refusal:))])
  }
}

/// The client's 0x012A or 0x0184: a refusal is answered at once, an accepted move asks the store,
/// and the intent stays unsettled until the answer.
fn satchel_moved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: satchel_move.Asked,
) -> #(State, List(Out)) {
  let named = case asked {
    satchel_move.MoveInAsked(request:) -> [request.item_guid]
    satchel_move.MoveOutAsked(..) -> []
  }
  use <- unless_offered(state:, guids: named, refused: fn(guid) {
    intent_refused(state:, seq:, frame: busy_frame(guid))
  })
  case
    satchel_move.take(
      items: state.items,
      materials: state.materials,
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      asked:,
    )
  {
    Ok(satchel_move.Refused(effects:)) -> {
      let #(logs, frames) = inventory_effects(effects:)
      intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    }
    Ok(satchel_move.Asks(moving:)) ->
      asks_store(
        state:,
        request: satchel_move.request(
          moving:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.MovingSatchel(moving:, facts:, seq:),
      )
    Error(refusal) -> #(state, [Breaks(text: inventory.describe(refusal:))])
  }
}

/// The client's 0x00BE.
fn bought(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  buy buy: vendor_purchase_message.VendorPurchase,
) -> #(State, List(Out)) {
  purchase_decided(
    state:,
    rules:,
    facts:,
    seq: Some(seq),
    before: [],
    taken: vendor_purchase.take(
      buy:,
      items: state.items,
      currencies: state.currencies,
      materials: state.materials,
      opened: interaction.vendor_of(window: state.window),
      life: facts.life,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      vendors: rules.quests.vendors,
      now_unix_ms: step.unix_milliseconds(now:),
      refund_window_ms: rules.numbers.refund_window_ms,
      logged: state.logged,
    ),
  )
}

/// The client's 0x00BB.
fn bought_back(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  back back: vendor_buyback.VendorBuyback,
) -> #(State, List(Out)) {
  purchase_decided(
    state:,
    rules:,
    facts:,
    seq: Some(seq),
    before: [],
    taken: vendor_purchase.take_back(
      back:,
      items: state.items,
      currencies: state.currencies,
      materials: state.materials,
      opened: interaction.vendor_of(window: state.window),
      buyback: state.buyback,
      life: facts.life,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      vendors: rules.quests.vendors,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    ),
  )
}

/// A development command's `!item`: the items are a purchase of no cost with no vendor; the
/// command's info line is written when the store is asked, and a bag with no room is the
/// rule's one system line with nothing asked.
fn given(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  item2_id item2_id: Item2Id,
  count count: Int,
  logged_as logged_as: String,
) -> #(State, List(Out)) {
  let taken =
    vendor_purchase.given(
      item2_id:,
      count:,
      materials: state.materials,
      items: state.items,
      currencies: state.currencies,
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    )
  let before = case taken {
    Ok(vendor_purchase.Asks(..)) -> [Log(level: LogInfo, text: logged_as)]
    Ok(vendor_purchase.Refused(..)) | Error(vendor_trade.NoItemRow(..)) -> []
  }
  purchase_decided(state:, rules:, facts:, seq: None, before:, taken:)
}

/// What the rule made of a buy, a buy back or items a command gives, after the log lines
/// `before`: a refusal is answered, an accepted one draws the entropy its made stacks roll from
/// and asks the store, and a refusal that ends the connection ends it.
fn purchase_decided(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  before before: List(Out),
  taken taken: Result(vendor_purchase.Taken, vendor_trade.Refusal),
) -> #(State, List(Out)) {
  case taken {
    Ok(vendor_purchase.Refused(effects:, logged:)) -> {
      let #(logs, frames) = trade_effects(effects:)
      let state = State(..state, logged:)
      let #(state, outs) =
        settled_or_written(
          state:,
          seq:,
          before: logs,
          frames:,
          told: quiet,
          copied: [],
        )
      #(state, list.append(before, outs))
    }
    Ok(vendor_purchase.Asks(purchase:, logged:)) -> {
      let state = State(..state, logged:)
      let #(state, next) =
        draws_or(
          state:,
          count: vendor_purchase.entropy_needed(purchase:, tables: rules.tables),
          waiting: character.WaitingPurchase(purchase:, facts:, seq:),
          otherwise: fn(state) {
            ask_purchase(state:, rules:, purchase:, facts:, seq:, entropy: <<>>)
          },
        )
      #(state, list.append(before, next))
    }
    Error(refusal) -> #(
      state,
      list.append(before, [Breaks(text: vendor_trade.describe(refusal:))]),
    )
  }
}

/// The store is asked for the purchase, its made stacks rolled from `entropy`.
fn ask_purchase(
  state state: State,
  rules rules: Rules,
  purchase purchase: vendor_purchase.Purchase,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let purchase =
    vendor_purchase.rolled(purchase:, tables: rules.tables, entropy:)
  asks_store(
    state:,
    request: vendor_purchase.request(
      purchase:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    ),
    kind: character_ask.Buying(purchase:, facts:, seq:),
  )
}

/// The client's 0x0166 or 0x0167.
fn sold(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: vendor_sale.Asked,
) -> #(State, List(Out)) {
  // A sale of junk passes over the offered stacks.
  let #(named, items) = case asked {
    vendor_sale.StackAsked(request:) -> #(
      guid_at(state:, place: request.place),
      state.items,
    )
    vendor_sale.JunkAsked(..) -> #(
      [],
      item_lookup.without(
        items: state.items,
        guids: trade.offered(trade: state.trade, items: state.items),
      ),
    )
  }
  use <- unless_offered(state:, guids: named, refused: fn(guid) {
    intent_refused(state:, seq:, frame: busy_frame(guid))
  })
  case
    vendor_sale.take(
      asked:,
      items:,
      currencies: state.currencies,
      opened: interaction.vendor_of(window: state.window),
      life: facts.life,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      vendors: rules.quests.vendors,
      now_unix_ms: step.unix_milliseconds(now:),
      logged: state.logged,
    )
  {
    Ok(vendor_sale.Refused(effects:, logged:)) -> {
      let #(logs, frames) = trade_effects(effects:)
      intent_settled(
        state: State(..state, logged:),
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    }
    Ok(vendor_sale.Asks(sale:, logged:)) ->
      asks_store(
        state: State(..state, logged:),
        request: vendor_sale.request(
          sale:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.Selling(sale:, facts:, seq:),
      )
    Error(refusal) -> #(state, [Breaks(text: vendor_trade.describe(refusal:))])
  }
}

/// The client's 0x14C: a refusal is answered at once, an accepted repair asks the store. An
/// item offered in a trade is repaired as any other, and its offer is then taken back
/// (`items_left`).
fn repair_taken(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  repair repair: VendorRepair,
) -> #(State, List(Out)) {
  case
    vendor_repair.take(
      repair:,
      items: state.items,
      currencies: state.currencies,
      opened: interaction.vendor_of(window: state.window),
      life: facts.life,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      vendors: rules.quests.vendors,
      logged: state.logged,
    )
  {
    Ok(vendor_repair.Refused(effects:, logged:)) -> {
      let #(logs, frames) = trade_effects(effects:)
      intent_settled(
        state: State(..state, logged:),
        seq:,
        before: logs,
        frames:,
        told: quiet,
        copied: [],
      )
    }
    Ok(vendor_repair.Asks(repair:, logged:)) ->
      asks_store(
        // The repair writes losses a place save holds, so no later save repeats the last one.
        state: State(
          ..state,
          logged:,
          saves: character.forget_acknowledged(saves: state.saves),
        ),
        request: vendor_repair.request(
          repair:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.Repairing(repair:, facts:, seq:),
      )
    Error(refusal) -> #(state, [Breaks(text: vendor_trade.describe(refusal:))])
  }
}

/// The client's 0x00D7: a refusal is logged, a full bag is told as Item_InventoryFull, and a
/// conversion that passes is one save of the store. A stack offered in the open trade is not
/// taken.
fn conversion_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: ResourceConvert,
) -> #(State, List(Out)) {
  case
    conversion.decide(
      request:,
      window: interaction.converter_held(
        window: state.window,
        player: standing_of(state:, place: facts.place),
        facts:,
        tables: rules.tables,
      ),
      holdings: conversion_holdings(state:),
      tables: rules.tables,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    Error(conversion.NoRoom(item_guid: Some(guid), ..) as refusal) ->
      answered_intent(
        state:,
        seq:,
        logged: [
          Log(level: LogWarning, text: conversion.describe(refusal:)),
        ],
        frames: [inventory.failed(guid:, code: inventory.inventory_full)],
      )
    Error(refusal) ->
      intent_dropped(state:, seq:, text: conversion.describe(refusal:))
    Ok(converting) -> {
      let state = State(..state, logged: converting.logged)
      unless_offered(
        state:,
        guids: list.map(converting.taken, fn(stack) { stack.item_guid }),
        refused: fn(guid) {
          intent_refused(state:, seq:, frame: busy_frame(guid))
        },
        taken: fn() {
          asks_store(
            state:,
            request: store.Items(store.ConvertResource(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              taken: converting.taken,
              satchel: converting.satchel,
              placed: converting.placed,
              currencies: converting.currencies,
              account_currencies: converting.account_currencies,
              reputations: converting.reputations,
            )),
            kind: character_ask.Converting(converting:, facts:, seq:),
          )
        },
      )
    }
  }
}

/// What the reputation gains reach, for the achievements.
fn standings_reached(
  gains: List(reputation_standing.Gain),
) -> List(achievement_earn.Subject) {
  list.map(gains, fn(gain) {
    achievement_stands.standing_reached(
      faction2_id: gain.faction2_id,
      reputation: gain.after,
    )
  })
}

/// What the character holds that a conversion reads and changes.
fn conversion_holdings(state state: State) -> conversion.Holdings {
  conversion.Holdings(
    items: state.items,
    materials: state.materials,
    currencies: state.currencies,
    account_currencies: state.account_currencies,
    standings: state.standings,
    base_faction: state.loaded.faction_id,
    logged: state.logged,
  )
}

/// The player died: each worn item that holds durability loses a share of it at once, the
/// client is told and the unit is given the items and, when one broke, its gear
/// (`items_left`). The store is asked nothing, so a death never waits for it: the next place
/// save writes the wear, and a move of the item before that writes it with the place
/// (`store.ItemMove`). Nothing worn with durability left does nothing.
fn worn_by_death(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let percent = rules.numbers.gear_death_loss_percent
  case wear.taken(tables: rules.tables, items: state.items, percent:) {
    [] -> #(state, [])
    worn -> {
      let held_before = state.items
      let #(items, effects) =
        wear.death(
          tables: rules.tables,
          items: held_before,
          worn:,
          amount: int.to_float(percent) /. 100.0,
          unit_id: facts.own_unit_id,
        )
      let #(logs, frames) = trade_effects(effects:)
      items_left(
        state:,
        rules:,
        now:,
        facts:,
        seq: None,
        left: ItemsLeft(
          logs:,
          frames:,
          items:,
          currencies: state.currencies,
          buyback: state.buyback,
          spend_answered: None,
          timer: fn(held) {
            items_timer(before: held_before, after: held, now:)
          },
        ),
      )
    }
  }
}

/// The character is taught a recipe, by its unit or as an achievement's reward (`kind` makes the
/// ask of either): one the table has no row for or the character holds
/// asks nothing and writes nothing, any other is saved by the store first and told on its answer
/// (`learn_answered`).
fn learn_taken(
  state state: State,
  rules rules: Rules,
  tradeskill_schematic2_ids tradeskill_schematic2_ids: List(Int),
  asking kind: fn(List(schematic_learned.SchematicLearned)) ->
    character_ask.Kind,
) -> #(State, List(Out)) {
  let taught =
    schematic_book.taught(
      known: state.schematics,
      tables: rules.tables,
      recipes: tradeskill_schematic2_ids,
      places: places_of(state:),
    )
  let dropped = case taught.dropped {
    [] -> []
    _ -> [
      Log(
        level: LogWarning,
        text: "a learn of a recipe was dropped: "
          <> schematic_book.dropped_text(dropped: taught.dropped),
      ),
    ]
  }
  case taught.told, taught.dropped {
    [_, ..], _ -> {
      let #(state, asked) =
        asks_store(
          state:,
          request: store.Schematics(store.LearnSchematic(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_schematic2_ids: schematic_book.ids(messages: taught.told),
          )),
          kind: kind(taught.told),
        )
      #(state, list.append(dropped, asked))
    }
    [], [_, ..] -> #(state, dropped)
    [], [] -> #(state, [
      Log(
        level: LogDebug,
        text: "a learn of "
          <> schematic_book.named(recipes: tradeskill_schematic2_ids)
          <> ", which the character holds, was dropped",
      ),
    ])
  }
}

/// Who taught a recipe: the player (an item, a trainer, a grid craft), or an achievement that
/// rewards it, learned at `now_filetime`. A reward's tick is one no player asked for, so it goes
/// with the judging, which lets the player play on when its save gets no answer.
type Teacher {
  TaughtByPlayer
  TaughtByReward(now_filetime: Int)
}

/// The state that owes a judging of the saved state: from `now_filetime`, unless one is owed or
/// unanswered already, which keeps its own moment (a play's rows are complete from the play).
fn judging_owed(state state: State, now_filetime now_filetime: Int) -> State {
  let played_filetime = case state.stands {
    character.StandsOwed(played_filetime:)
    | character.StandsAsked(played_filetime:) -> played_filetime
    character.StandsJudged -> now_filetime
  }
  State(..state, stands: character.StandsOwed(played_filetime:))
}

/// The store answered a learn. Each recipe told is added to the set and told in one 0x085F,
/// because the client holds only a recipe this login told it and the set lacked it
/// (`schematic_book`); the unit is given the set in one items copy. A learn the player made tells
/// its recipe whether the store added it or held it already; a list of rewards tells the ids the
/// save added. A recipe the set lacked and a slot names ticks: one the player taught is owed to
/// the achievements (`achievements_owed_by`), and a reward's owes the judging of the saved state
/// (`Teacher`). A character another login holds, or an id the database refused, changes nothing,
/// tells nothing and owes nothing, and play goes on.
fn learn_answered(
  state state: State,
  rules rules: Rules,
  messages messages: List(schematic_learned.SchematicLearned),
  by by: Teacher,
  answer answer: store.SchematicsAnswer,
) -> #(State, List(Out)) {
  let named = schematic_book.named(recipes: schematic_book.ids(messages:))
  case answer {
    store.Learned(added:) -> {
      let #(told, logs) = case by, added {
        TaughtByPlayer, [] -> #(messages, [
          already_stored_log(
            named:,
            earlier: "the character learned it before, and the answer was not seen",
          ),
        ])
        TaughtByPlayer, _ -> #(messages, [])
        TaughtByReward(..), _ -> #(
          list.filter(messages, fn(message) {
            list.contains(added, message.tradeskill_schematic2_id)
          }),
          [],
        )
      }
      recipes_told(state:, rules:, messages: told, by:, logs:)
    }
    // A later login refuses every save that follows, so no other reward recipe is asked.
    store.NotHeld -> #(State(..state, recipes_owed: []), [
      not_held_log(named: "the learn of " <> named, holder: "a later login"),
    ])
    store.SchematicRefused(constraint:) -> #(state, [
      refused_log(named:, constraint:, undone: "learned"),
    ])
  }
}

/// The recipes `messages` are added to the set, owed to the achievements (`Teacher`) and told,
/// with one items copy for them all.
fn recipes_told(
  state state: State,
  rules rules: Rules,
  messages messages: List(schematic_learned.SchematicLearned),
  by by: Teacher,
  logs logs: List(Out),
) -> #(State, List(Out)) {
  use <- bool.guard(when: list.is_empty(messages), return: #(state, logs))
  let ids = schematic_book.ids(messages:)
  let subjects =
    list.filter(ids, fn(id) { !set.contains(state.schematics, id) })
    |> list.map(achievement_earn.Schematic)
  let taught =
    State(..state, schematics: list.fold(ids, state.schematics, set.insert))
  let owed = case by {
    TaughtByPlayer -> achievements_owed_by(state: taught, rules:, subjects:)
    TaughtByReward(now_filetime:) ->
      case
        list.any(subjects, fn(subject) {
          achievement_earn.names(tables: rules.tables, subject:)
        })
      {
        True -> judging_owed(state: taught, now_filetime:)
        False -> taught
      }
  }
  let #(state, written) =
    writing(
      state: owed,
      frames: list.map(messages, fn(message) { schematic_book.frame(message:) }),
    )
  let #(state, copied, _) = items_copied(state:, items: state.items, before: [])
  #(state, list.flatten([logs, written, copied]))
}

/// The client's 0x0857: a learn from no open trainer window or for a tradeskill the window does
/// not list, a learn the client's window never offers, or of an entry the book holds active,
/// settles the intent at once with no frame; an accepted learn or swap asks the store to save its
/// entries. The book, the client's 0x0860 and the intent wait for the answer, so a second click is
/// judged against the book that answer leaves (`tradeskill_answered`).
fn tradeskill_taken(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  learn learn: TradeskillId,
  replaced replaced: Option(TradeskillId),
) -> #(State, List(Out)) {
  let named = "the learn of the tradeskill " <> int.to_string(learn.value)
  case
    tradeskill_trainer.admits(
      opened: interaction.trainer_of(window: state.window),
      learn:,
    )
  {
    Error(not_taken) ->
      tradeskill_refused(
        state:,
        seq:,
        named:,
        words: tradeskill_trainer.refusal_words(reason: not_taken),
        frames: [],
      )
    Ok(Nil) ->
      case
        tradeskill_book.learn(
          book: state.tradeskills,
          tables: rules.tables,
          tradeskill_id: learn,
          replaced:,
        )
      {
        tradeskill_book.Learned(changes:, ..) ->
          tradeskills_asked(state:, rules:, changes:, facts:, seq: Some(seq))
        tradeskill_book.AlreadyActive ->
          intent_settled(
            state:,
            seq:,
            before: [
              Log(
                level: LogDebug,
                text: named
                  <> " changed nothing: the character holds it as an active entry",
              ),
            ],
            frames: [],
            told: quiet,
            copied: [],
          )
        tradeskill_book.Refused(reason:) ->
          tradeskill_refused(
            state:,
            seq:,
            named:,
            words: tradeskill_book.refusal_words(reason:),
            frames: [],
          )
      }
  }
}

/// The ask of the store to save the entries `changes`, for the client's intent `seq` when a
/// learn made them and for none when a level-up gave them.
fn tradeskills_asked(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldTradeskill),
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
) -> #(State, List(Out)) {
  asks_store(
    state:,
    request: store.Tradeskills(store.SaveTradeskills(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      changes:,
    )),
    kind: character_ask.Tradeskilling(changes:, facts:, seq:),
  )
}

/// A learn or a change of talents that is not taken: one log line (a warning the first time its
/// key is met on the connection, a debug line after), and the intent settles at once with
/// `frames`.
fn tradeskill_refused(
  state state: State,
  seq seq: Int,
  named named: String,
  words words: tradeskill_book.RefusalWords,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(level, logged) =
    interaction.log_level(key: words.key, logged: state.logged)
  intent_settled(
    state: State(..state, logged:),
    seq:,
    before: [Log(level:, text: named <> " is refused: " <> words.text)],
    frames:,
    told: quiet,
    copied: [],
  )
}

/// The client's 0x084E or 0x0858, judged by `talents.pick` or `talents.reset`: a change the
/// client would not send changes nothing, is logged and is answered with the tradeskill's present
/// 0x0860, and any other is asked of the store. The answer corrects a client that shows older
/// picks: a craft's 0x0860 goes by the unit and can reach the client after that of a pick or a
/// reset made since.
fn talent_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  asked asked: intent_character.TalentAsked,
) -> #(State, List(Out)) {
  let ask = fn(request) {
    asks_store(
      state:,
      request: store.Talents(request),
      kind: character_ask.ChangingTalents(request:, seq:),
    )
  }
  let #(change, changed) = case asked {
    intent_character.TalentPick(tradeskill_id:, ..) -> #("pick", tradeskill_id)
    intent_character.TalentReset(tradeskill_id:) -> #("reset", tradeskill_id)
  }
  let refused = fn(words) {
    tradeskill_refused(
      state:,
      seq:,
      named: "the talent "
        <> change
        <> " of the tradeskill "
        <> int.to_string(changed.value),
      words:,
      frames: profession_told(state:, rules:, tradeskill_id: changed.value),
    )
  }
  use <- bool.lazy_guard(
    when: option.is_some(state.grid_craft.finishing),
    return: fn() { refused(talents.finishing_words()) },
  )
  case asked {
    intent_character.TalentPick(tradeskill_id:, tier_index:, bonus_id:) ->
      case
        talents.pick(
          book: state.tradeskills,
          talents: talents_of(state:, rules:),
          tables: rules.tables,
          tradeskill_id: tradeskill_id.value,
          tier_index:,
          bonus_id:,
        )
      {
        Error(reason) -> refused(talents.pick_words(reason:))
        Ok(pick) ->
          ask(store.PickTalent(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            pick:,
          ))
      }
    intent_character.TalentReset(tradeskill_id:) ->
      case
        talents.reset(
          book: state.tradeskills,
          picks: state.talent_picks,
          currencies: state.currencies,
          tables: rules.tables,
          tradeskill_id: tradeskill_id.value,
        )
      {
        Error(reason) -> refused(talents.reset_words(reason:))
        Ok(talents.Reset(tradeskill_id:, picks:, price:)) ->
          ask(store.ResetTalents(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_id:,
            picks:,
            price:,
          ))
      }
  }
}

/// The store answered a change of the picked talents. A pick stored, or already stored, is kept
/// and told in the tradeskill's 0x0860. A reset drops the tradeskill's picks and tells its
/// 0x0860 and then the currency's 0x0919, in that order because the talent window redraws at
/// the currency change (`TradeskillTalents.lua`). Anything else changes nothing and tells
/// nothing, and play goes on.
fn talents_answered(
  state state: State,
  rules rules: Rules,
  request request: store.TalentsRequest,
  seq seq: Int,
  answer answer: store.TalentsAnswer,
) -> #(State, List(Out)) {
  let settled = fn(state, logs, frames) {
    intent_settled(state:, seq:, before: logs, frames:, told: quiet, copied: [])
  }
  let picked = fn(pick: store.HeldTalent, logs) {
    let state = State(..state, talent_picks: [pick, ..state.talent_picks])
    settled(
      state,
      logs,
      list.append(
        profession_told(state:, rules:, tradeskill_id: pick.tradeskill_id),
        bonuses_told(state:, rules:),
      ),
    )
  }
  let named = talents.save_named(request:)
  let unchanged = fn(why) {
    settled(
      state,
      [Log(level: LogWarning, text: named <> " changed nothing: " <> why)],
      [],
    )
  }
  case request, answer {
    store.PickTalent(pick:, ..), store.TalentPicked -> picked(pick, [])
    store.PickTalent(pick:, ..), store.TalentAlreadyPicked ->
      picked(pick, [
        already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.PickTalent(..), store.TalentTierTaken ->
      unchanged("the store holds another pick in the tier")
    store.ResetTalents(tradeskill_id:, price:, ..), store.TalentsReset(amount:)
    -> {
      let state =
        State(
          ..state,
          talent_picks: list.filter(state.talent_picks, fn(pick) {
            pick.tradeskill_id != tradeskill_id
          }),
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id: price.currency_type_id,
            total: amount,
          ),
        )
      settled(
        state,
        [],
        list.flatten([
          profession_told(state:, rules:, tradeskill_id:),
          [
            currency.changed_frame(
              currency_type_id: price.currency_type_id,
              total: amount,
            ),
          ],
          bonuses_told(state:, rules:),
        ]),
      )
    }
    store.ResetTalents(..), store.TalentsNotReset ->
      unchanged("the store holds other picks or another amount")
    _, store.TalentsNotHeld ->
      settled(state, [not_held_log(named:, holder: "a later login")], [])
    _, store.TalentsRefused(constraint:) ->
      settled(state, [refused_log(named:, constraint:, undone: "saved")], [])
    store.PickTalent(..), store.TalentsReset(..)
    | store.PickTalent(..), store.TalentsNotReset
    | store.ResetTalents(..), store.TalentPicked
    | store.ResetTalents(..), store.TalentAlreadyPicked
    | store.ResetTalents(..), store.TalentTierTaken
    -> panic as "the store answers a talent request with an answer of its kind"
  }
}

/// The store answered a tradeskill save: entries stored, or already stored, are written to the
/// book and told in one 0x0860 each, in the order of the changes, because the client holds only
/// an entry this login told it; the frames ride in the settled intent, or are written when a
/// level-up asked (no intent), followed by what the new
/// book counts for the quests (the 0x361 and 0x35C of `settled_by`). A character another login
/// holds, or an entry the database refused, changes nothing and tells nothing, and play goes on.
fn tradeskill_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  changes changes: List(store.HeldTradeskill),
  seq seq: Option(Int),
  answer answer: store.TradeskillsAnswer,
) -> #(State, List(Out)) {
  let named = tradeskill_book.save_named(changes:)
  let told = fn(logs) {
    let #(state, joined) =
      auto_recipes_joined(
        state: State(
          ..state,
          tradeskills: tradeskill_book.applied(
            book: state.tradeskills,
            changes:,
          ),
        ),
        rules:,
      )
    let #(state, copy, waits) = case joined {
      True -> items_copied(state:, items: state.items, before: [])
      False -> #(state, [], [])
    }
    let state = tiers_owed(state:, rules:, changes:)
    let #(state, settled) = settled_by(state:, rules:, now:, facts:)
    settled_or_written(
      state:,
      seq:,
      before: list.append(logs, copy),
      frames: list.append(
        profession_frames(state:, rules:, entries: changes),
        settled.frames,
      ),
      told: Told(..settled, frames: []),
      copied: waits,
    )
  }
  let nothing_told = fn(log) {
    settled_or_written(
      state:,
      seq:,
      before: [log],
      frames: [],
      told: quiet,
      copied: [],
    )
  }
  case answer {
    store.TradeskillsSaved -> told([])
    store.TradeskillsAlreadyStored ->
      told([
        already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.TradeskillsNotHeld ->
      nothing_told(not_held_log(named:, holder: "a later login"))
    store.TradeskillsRefused(constraint:) ->
      nothing_told(refused_log(named:, constraint:, undone: "saved"))
  }
}

/// What a saved flight path node does: the node joins the character's set and the client is
/// told in one 0x0186, which rides in the settled intent. A node another save already stored
/// does the same, as the client was not told. A character another login holds, or a node the
/// database refused, changes nothing and tells nothing, and play goes on.
fn taxi_node_answered(
  state state: State,
  node_id node_id: Int,
  seq seq: Int,
  answer answer: store.TaxiNodesAnswer,
) -> #(State, List(Out)) {
  let named = "the unlock of the flight path node " <> int.to_string(node_id)
  let told = fn(logs) {
    intent_settled(
      state: State(
        ..state,
        taxi_nodes: taxi_unlock.added(nodes: state.taxi_nodes, node_id:),
      ),
      seq:,
      before: logs,
      frames: [taxi_unlock.unlocked_frame(node_id:)],
      told: quiet,
      copied: [],
    )
  }
  let nothing_told = fn(log) {
    intent_settled(
      state:,
      seq:,
      before: [log],
      frames: [],
      told: quiet,
      copied: [],
    )
  }
  case answer {
    store.TaxiNodeSaved -> told([])
    store.TaxiNodeAlreadyStored ->
      told([
        already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.TaxiNodeNotHeld ->
      nothing_told(not_held_log(named:, holder: "a later login"))
    store.TaxiNodeRefused(constraint:) ->
      nothing_told(refused_log(named:, constraint:, undone: "saved"))
  }
}

/// A request the client never sends, or the server does not answer: the intent settles at once
/// with nothing sent, and the step logs `text`.
fn intent_dropped(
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
fn intent_refused(
  state state: State,
  seq seq: Int,
  frame frame: Frame,
) -> #(State, List(Out)) {
  answered_intent(state:, seq:, logged: [], frames: [frame])
}

/// The client's 0x06BD for `path`, decided by `path_window.decide` against the combat fact the
/// unit forwarded with it, the character's mask and its Service Token total: a path the client
/// never asks for is logged and answered with nothing, a refusal is one 0x06BE with the code
/// and the whole mask, and an allowed unlock asks the store to set the mask and debit the cost
/// together, the intent staying unsettled until the answer.
fn path_unlock_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  path path: Int,
) -> #(State, List(Out)) {
  case path_window.cost(tables: rules.tables) {
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the path unlock's cost, GameFormula row "
          <> int.to_string(path_window.cost_formula)
          <> ", is missing from the tables",
      ),
    ])
    Ok(cost) ->
      path_unlock_decided(
        state:,
        rules:,
        seq:,
        decision: path_window.decide(
          cost:,
          path:,
          in_combat: facts.life.in_combat,
          unlocked_paths: state.unlocked_paths,
          tokens: path_window.tokens_held(
            account_currencies: state.account_currencies,
          ),
        ),
      )
  }
}

/// The outs of the decision on a path unlock.
fn path_unlock_decided(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  decision decision: path_window.Decision,
) -> #(State, List(Out)) {
  case decision {
    path_window.Ignored(text:) -> intent_dropped(state:, seq:, text:)
    path_window.Refused(code:) ->
      intent_refused(
        state:,
        seq:,
        frame: path_window.result_frame(
          result: code,
          unlocked_paths: state.unlocked_paths,
        ),
      )
    path_window.Asks(unlock:) ->
      asks_store(
        state:,
        request: store.Items(store.UnlockPath(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          held_paths: unlock.held_paths,
          paths_after: unlock.paths_after,
          account_currency_type_id: path_window.service_token_type,
          held: unlock.held,
          after: unlock.after,
        )),
        kind: character_ask.Unlocking(unlock:, seq:),
      )
  }
}

/// The store answered a path unlock. `CurrencySet` is the total the account holds after the
/// debit: the mask and the snapshot take it, and the intent settles with the new total and the
/// new mask. A request that found the login or the held state changed, or that the database
/// refused, ends the connection with the mask and the tokens kept, because the client holds
/// what the character held when it asked and no frame repairs it.
fn unlock_answered(
  state state: State,
  unlock unlock: path_window.Unlock,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let named = path_window.named(unlock:)
  case answer {
    store.CurrencySet(amount:) ->
      intent_settled(
        state: State(
          ..state,
          unlocked_paths: unlock.paths_after,
          account_currencies: account_currency.saved_total(
            account_currencies: state.account_currencies,
            account_currency_type_id: path_window.service_token_type,
            amount:,
          ),
        ),
        seq:,
        before: [],
        frames: path_window.saved_frames(
          unlock: path_window.Unlock(..unlock, after: amount),
        ),
        told: quiet,
        copied: [],
      )
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) ->
      items_answer_ends(
        state:,
        named:,
        answer:,
        held: "the mask or the tokens",
        asked: "a path unlock",
      )
  }
}

/// The ends of a store answer a path unlock or a path change does not settle on, the state
/// kept. `ItemsNotSaved` found a later login holding the character or `held` not as the server
/// held it, and `SaveRefused` is the database's refusal: the client holds what the character
/// held when it asked and no frame repairs it. Any other answer is none the request `asked` for.
fn items_answer_ends(
  state state: State,
  named named: String,
  answer answer: store.ItemsAnswer,
  held held: String,
  asked asked: String,
) -> #(State, List(Out)) {
  #(state, [
    case answer {
      store.ItemsNotSaved ->
        Ends(
          level: LogWarning,
          text: named
            <> ": a later login holds the character, or "
            <> held
            <> " are not as the server held them",
        )
      store.SaveRefused(constraint:) ->
        Ends(
          level: LogError,
          text: named
            <> ": the store refused the change by the constraint "
            <> constraint,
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
      | store.DailyLoginAlreadyClaimed(..) ->
        Ends(
          level: LogError,
          text: named <> ": the answer is none " <> asked <> " asked for",
        )
    },
  ])
}

// ---- the daily login window: the day counted at entry, the timer and the claim ----

/// The account's daily login row at `now`, with the day counted, and the rewards the client
/// counts (`daily_login.counted`).
fn login_counted(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(daily_login.Reward)) {
  let rewards = daily_login.rewards(tables: rules.tables)
  let held =
    daily_login.counted(
      held: state.daily_login,
      unix_ms: step.unix_milliseconds(now:),
      last_day: daily_login.last_day(rewards:),
    )
  #(State(..state, daily_login: held), rewards)
}

/// The frame of the account's daily login state as the client's window reads it at `now`.
fn login_update_frame(state state: State, now now: Now) -> Frame {
  daily_login.update_frame(update: daily_login.update(
    held: state.daily_login,
    unix_ms: step.unix_milliseconds(now:),
  ))
}

/// The state of the window and the result `result` of the claim's operation, for a claim that
/// saved nothing.
fn login_refused(
  state state: State,
  now now: Now,
  result result: Int,
) -> #(State, List(Out)) {
  event_outs(
    state:,
    told: Told(..quiet, frames: [
      login_update_frame(state:, now:),
      daily_login.result_frame(
        operation: daily_login.operation_request_rewards,
        result:,
      ),
    ]),
  )
}

/// The frames written, then the timer for the next login day.
fn login_told(
  state state: State,
  now now: Now,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(state, written) = writing(state:, frames:)
  let #(state, tail, _) = tail_outs(state:, told: quiet)
  #(
    state,
    list.flatten([
      written,
      [
        StartsDailyLoginTimer(
          after_ms: daily_login.ms_to_next_day(unix_ms: step.unix_milliseconds(
            now:,
          )),
        ),
      ],
      tail,
    ]),
  )
}

/// The player entered the world: the day is counted, the state sent and the timer set for the
/// next UTC midnight. A player the state was already sent to in this stay (a rejoin after the
/// Holocrypt, a resume) is sent it again only when a day was counted meanwhile; the client keeps
/// the window's state across the join, so the timer alone starts again.
fn daily_login_entered(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  let held = state.daily_login
  let #(state, _) = login_counted(state:, rules:, now:)
  let frames = case state.daily_login_told && state.daily_login == held {
    True -> []
    False -> [login_update_frame(state:, now:)]
  }
  login_told(state: State(..state, daily_login_told: True), now:, frames:)
}

/// The day timer fired. Before the entry told the player nothing is counted or written, for the
/// entry counts the day itself; after it the new day is counted and the state sent again.
fn daily_login_due(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  case state.daily_login_told {
    False -> #(state, [])
    True -> {
      let #(state, _) = login_counted(state:, rules:, now:)
      login_told(state:, now:, frames: [login_update_frame(state:, now:)])
    }
  }
}

/// The client's 0x78F: the day is counted at the claim's time (the client's own timer may have
/// counted it first), and every waiting day is claimed. No day waiting is answered with the state
/// and GenericFail; else the store saves the claim and the answer tells the client.
fn daily_login_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  let #(state, rewards) = login_counted(state:, rules:, now:)
  case inventory.size(items: state.items, tables: rules.tables) {
    Ok(size) -> daily_login_claim_asked(state:, rules:, now:, rewards:, size:)
    Error(refusal) -> #(state, [
      Ends(
        level: LogError,
        text: "the claim of the daily login days, whose bags are not read: "
          <> inventory.describe(refusal:),
      ),
    ])
  }
}

/// The claim of the waiting days against the bags of `size` slots.
fn daily_login_claim_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  rewards rewards: List(daily_login.Reward),
  size size: Int,
) -> #(State, List(Out)) {
  let unix_ms = step.unix_milliseconds(now:)
  let claim =
    daily_login.claim(
      rewards:,
      held: state.daily_login,
      bags: state.items,
      place: fn(bags, item2_id, amount) {
        item_placement.place(
          tables: rules.tables,
          items: bags,
          size:,
          item2_id: Item2Id(item2_id),
          amount:,
          item_flags: 0,
          unix_ms:,
        )
      },
    )
  case claim {
    Error(daily_login.NothingWaiting) ->
      login_refused(state:, now:, result: daily_login.result_generic_fail)
    Ok(claim) -> {
      let #(state, asked) =
        asks_store(
          state:,
          request: store.Items(store.ClaimDailyLogin(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            expected_claimed_through: state.daily_login.claimed_through,
            daily_login: claim.daily_login,
            placed: claim.placed,
            held_days: claim.held_days,
          )),
          kind: character_ask.ClaimingDailyLogin(placed: claim.placed),
        )
      // An item the tables do not read keeps its day with the account, and the log says so.
      #(state, list.append(list.map(claim.unread, unread_day_log), asked))
    }
  }
}

/// The error line for a plain login day whose reward item the tables do not read.
fn unread_day_log(unread: daily_login.UnreadDay) -> Out {
  Log(
    level: LogError,
    text: "the claim of daily login day "
      <> int.to_string(unread.login_day)
      <> ", whose reward item "
      <> int.to_string(unread.item2_id)
      <> " is not read, so the day stays in the account's inventory: "
      <> unread.text,
  )
}

/// The store answered a daily login claim. Saved: the stacks the claim made and grew join the
/// bags, and the client is told the items, the row and the result Ok. A claim another sitting
/// made first leaves the bags alone: the row the store holds (with today counted) is sent with
/// the result AlreadyClaimed. A claim the store did not save ends the connection, the state kept.
fn daily_login_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  placed placed: List(store.Placed),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let unix_ms = step.unix_milliseconds(now:)
  case answer {
    store.DailyLoginClaimed(
      made:,
      daily_login: held,
      held_items:,
      account_currencies:,
    ) -> {
      let #(state, added) =
        account_items_added(
          state: State(..state, daily_login: held),
          rules:,
          added: held_items,
          account_currencies:,
        )
      claim_saved(
        state:,
        now:,
        seq: None,
        grow: list.flat_map(placed, fn(one) { one.grow }),
        made:,
        frames: daily_login.claimed_frames(
          tables: rules.tables,
          placed:,
          made:,
          held:,
          added:,
          unix_ms:,
        ),
      )
    }
    store.DailyLoginAlreadyClaimed(daily_login: stored) -> {
      // The stored row is counted for today as the character's own row is, with the cap of the
      // last reward day, not the character's own count.
      let #(state, _) =
        login_counted(state: State(..state, daily_login: stored), rules:, now:)
      login_refused(state:, now:, result: daily_login.result_already_claimed)
    }
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      items_answer_ends(
        state:,
        named: "the claim of the daily login days",
        answer:,
        held: "the account's daily login or the bags",
        asked: "a daily login claim",
      )
  }
}

/// The entries the account's inventory gained while in the world: held, their currencies' totals
/// as the store answered them, and the frames that tell them (`account_inventory.added_frames`).
fn account_items_added(
  state state: State,
  rules rules: Rules,
  added added: List(store.HeldAccountItem),
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> #(State, List(Frame)) {
  let state =
    State(
      ..state,
      account_items: list.append(state.account_items, added),
      account_currencies: account_currency.saved(
        account_currencies: state.account_currencies,
        totals: account_currencies,
      ),
    )
  #(
    state,
    account_inventory.added_frames(
      tables: rules.tables,
      added:,
      account_currencies: state.account_currencies,
    ),
  )
}

/// The client's 0x0839: the take of an entry of the account's inventory. `account_inventory.take`
/// judges the entry, its row and the player as the unit stands, then an item needs room in the
/// bags. A take that passes asks the store, and nothing changes before its answer. A refused take
/// is answered with its result, and the client is told to drop an entry the account does not hold.
fn account_item_take_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  entry_id entry_id: Int,
) -> #(State, List(Out)) {
  let named = take_named(entry_id:)
  case
    account_inventory.take(
      tables: rules.tables,
      held: state.account_items,
      entry_id:,
      asker: asker_of(state:, rules:, place: facts.place),
      dead: facts.life.dead,
      generic_unlocks: state.generic_unlocks,
      counts: entitlement_counts(state:, rules:),
    )
  {
    Error(refusal) -> {
      let removed = case refusal {
        account_inventory.NotHeld -> [
          account_inventory.removed_frame(entry_id:),
        ]
        account_inventory.RowNotInTables(..)
        | account_inventory.Refused(..)
        | account_inventory.PrerequisiteNotMet(..)
        | account_inventory.UnlockAlreadyHeld
        | account_inventory.PastMaxCount(..)
        | account_inventory.FortuneCoinsBlocked
        | account_inventory.EntryWaits -> []
      }
      intent_settled(
        state:,
        seq:,
        before: [
          Log(
            level: LogWarning,
            text: named <> ": " <> account_inventory.refusal_text(refusal:),
          ),
        ],
        frames: [
          account_inventory.result_frame(result: account_inventory.result_code(
            refusal:,
          )),
          ..removed
        ],
        told: quiet,
        copied: [],
      )
    }
    Ok(account_inventory.Take(entry_id:, keeps_entry:, grant:)) -> {
      let asked = fn(grant) {
        asks_store(
          state:,
          request: store.AccountItems(store.TakeAccountItem(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            entry_id:,
            keeps_entry:,
            grant:,
          )),
          kind: character_ask.TakingAccountItem(
            seq:,
            entry_id:,
            keeps_entry:,
            grant:,
          ),
        )
      }
      case grant {
        account_inventory.GrantsCurrency(account_currency_type_id:, amount:) ->
          asked(store.GrantedCurrency(account_currency_type_id:, amount:))
        account_inventory.GrantsEntitlement(entitlement_id:, count:, max_count:) ->
          asked(store.GrantedEntitlement(
            entitlement_id:,
            count:,
            most_stored: max_count
              - account_entitlement.count(
              counts: rules.given_entitlements,
              id: entitlement_id,
            ),
          ))
        account_inventory.GrantsItem(item2_id:) ->
          placed_item(
            state:,
            rules:,
            now:,
            seq: Some(seq),
            item2_id:,
            amount: 1,
            // An item from the account inventory is bound to the character, a marked guess:
            // the client's button reads 'Bind to Character'.
            item_flags: item_property.soulbound_bit,
            named:,
            then: fn(placed) { asked(store.GrantedItem(placed:)) },
          )
      }
    }
  }
}

/// What the log calls the take of an entry.
fn take_named(entry_id entry_id: Int) -> String {
  "the take of account inventory entry " <> int.to_string(entry_id)
}

/// The store answered a take. Taken: the entry leaves the list unless it can be taken again, the
/// result Ok is told, then the item joins the bags or the currency's total rises. The client's
/// window starts waiting for the bag only once Ok arrives, so Ok goes before the item. A
/// currency's old total goes first, as the entry's removal lowers the total the client shows
/// (`opcode.0x966.order`). An entry another login took is told as gone, with the total the
/// account holds. A take the store did not save ends the connection, the state kept.
fn account_item_take_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  entry_id entry_id: Int,
  keeps_entry keeps_entry: Bool,
  grant grant: store.AccountItemGrant,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  let without_entry = fn(state: State) {
    State(
      ..state,
      account_items: list.filter(state.account_items, fn(held) {
        held.entry_id != entry_id
      }),
    )
  }
  // The state with a currency's total as the store answered it, and the 0x0966 of one total.
  let holding = fn(state: State, account_currency_type_id, amount) {
    State(
      ..state,
      account_currencies: account_currency.saved_total(
        account_currencies: state.account_currencies,
        account_currency_type_id:,
        amount:,
      ),
    )
  }
  // The state with an entitlement's stored count as the store answered it.
  let having = fn(state: State, entitlement_id, stored) {
    State(
      ..state,
      account_entitlements: dict.insert(
        state.account_entitlements,
        entitlement_id,
        stored,
      ),
    )
  }
  // The state with the stored count of an entitlement whose take the store refused, and the
  // 0x0968 that sets the client's count to it; 0 is none to tell.
  let recounted = fn(entitlement_id, stored) {
    use <- bool.guard(when: stored == 0, return: #(state, []))
    let state = having(state, entitlement_id, stored)
    #(state, [
      account_entitlement.list_frame(
        counts: dict.take(entitlement_counts(state:, rules:), [entitlement_id]),
      ),
    ])
  }
  let listed = fn(account_currency_type_id, amount) {
    account_currency_frame.list_frame(totals: [
      store.HeldAccountCurrency(account_currency_type_id:, amount:),
    ])
  }
  let ok_frame = account_inventory.result_frame(result: daily_login.result_ok)
  // An answer that only tells the client, with nothing to save.
  let settled = fn(state, frames) {
    intent_settled(state:, seq:, before: [], frames:, told: quiet, copied: [])
  }
  let ends = fn(level, why) {
    #(state, [Ends(level:, text: take_named(entry_id:) <> why)])
  }
  case answer {
    store.AccountItemTaken(made:, total:) -> {
      let #(state, removed) = case keeps_entry {
        True -> #(state, [])
        False -> #(without_entry(state), [
          account_inventory.removed_frame(entry_id:),
        ])
      }
      let ok = list.append(removed, [ok_frame])
      case grant, total {
        store.GrantedItem(placed:), _ ->
          claim_saved(
            state:,
            now:,
            seq: Some(seq),
            grow: placed.grow,
            made:,
            frames: list.append(
              ok,
              item_frame.placed_frames(
                tables: rules.tables,
                made:,
                grow: placed.grow,
                now_unix_ms: step.unix_milliseconds(now:),
                reason: item_frame.script,
              ),
            ),
          )
        store.GrantedCurrency(account_currency_type_id:, amount:), Some(total)
        ->
          settled(
            holding(state, account_currency_type_id, total),
            list.append(removed, [
              listed(account_currency_type_id, total - amount),
              account_currency.total_frame(account_currency_type_id:, total:),
              ok_frame,
            ]),
          )
        store.GrantedCurrency(..), None ->
          panic as "a take of a currency is answered with its total"
        store.GrantedEntitlement(entitlement_id:, ..), Some(stored) -> {
          let state = having(state, entitlement_id, stored)
          let changed =
            account_inventory.changed_frame(
              entitlement_id:,
              count: account_entitlement.count(
                counts: entitlement_counts(state:, rules:),
                id: entitlement_id,
              ),
            )
          settled(state, list.append(removed, [changed, ok_frame]))
        }
        store.GrantedEntitlement(..), None ->
          panic as "a take of an entitlement is answered with its stored count"
      }
    }
    store.AccountItemGone(total:) -> {
      let #(state, totals) = case grant, total {
        store.GrantedEntitlement(entitlement_id:, ..), Some(stored) ->
          recounted(entitlement_id, stored)
        store.GrantedCurrency(account_currency_type_id:, ..), Some(amount) -> #(
          holding(state, account_currency_type_id, amount),
          [listed(account_currency_type_id, amount)],
        )
        store.GrantedCurrency(..), None
        | store.GrantedEntitlement(..), None
        | store.GrantedItem(..), _
        -> #(state, [])
      }
      settled(without_entry(state), [
        account_inventory.result_frame(
          result: account_inventory.result_invalid_account_item,
        ),
        account_inventory.removed_frame(entry_id:),
        ..totals
      ])
    }
    store.AccountItemNotSaved ->
      ends(
        LogWarning,
        ": a later login holds the character, or the bags are not as the server held them",
      )
    store.AccountItemSaveRefused(constraint:) ->
      ends(
        LogError,
        ": the store refused the change by the constraint " <> constraint,
      )
    store.AccountItemOverCap(stored:) -> {
      let #(state, counts) = case grant {
        store.GrantedEntitlement(entitlement_id:, ..) ->
          recounted(entitlement_id, stored)
        store.GrantedItem(..) | store.GrantedCurrency(..) ->
          panic as "only a take of an entitlement can pass its most"
      }
      settled(state, [
        account_inventory.result_frame(
          result: account_inventory.result_max_entitlement_count,
        ),
        ..counts
      ])
    }
    store.AccountItemAdded(..)
    | store.OfferBought(..)
    | store.OfferTooDear(..)
    | store.PurchasesListed(..) ->
      panic as "a take of an account item is answered with what it took"
  }
}

/// The store answered a new entry of the account's inventory: it is held and told.
fn account_item_given(
  state state: State,
  rules rules: Rules,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.AccountItemAdded(held:, account_currencies:) -> {
      let #(state, frames) =
        account_items_added(state:, rules:, added: [held], account_currencies:)
      event_outs(state:, told: Told(..quiet, frames:))
    }
    store.AccountItemSaveRefused(constraint:) -> #(state, [
      Log(
        level: LogError,
        text: "a new account item: the store refused it by the constraint "
          <> constraint,
      ),
    ])
    store.AccountItemTaken(..)
    | store.AccountItemGone(..)
    | store.AccountItemOverCap(..)
    | store.AccountItemNotSaved
    | store.OfferBought(..)
    | store.OfferTooDear(..)
    | store.PurchasesListed(..) ->
      panic as "a new account item is answered with its entry"
  }
}

/// A claim of items the store saved: the stacks that grew and the stacks made join the bags, the
/// client's copy of them is made, `frames` are told and the items' timer is set for what the bags
/// now hold. The intent `seq`, when one asked, is settled with `frames` once the unit holds
/// the new items.
fn claim_saved(
  state state: State,
  now now: Now,
  seq seq: Option(Int),
  grow grow: List(store.StackGrowth),
  made made: List(store.HeldItem),
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let before = state.items
  let items = list.append(inventory.grown(items: before, grow:), made)
  let state = State(..state, items:)
  let #(state, copied, waits) = case items != before {
    True -> items_copied(state:, items:, before: [])
    False -> #(state, [], [])
  }
  let #(state, told) =
    settled_or_written(
      state:,
      seq:,
      before: copied,
      frames:,
      told: quiet,
      copied: waits,
    )
  #(state, list.append(told, items_timer(before:, after: items, now:)))
}

/// The client's 0x7CE: the claim of a reward track milestone. `contract_track.claim` holds the
/// client's own check (`RewardTrackCanClaim`) and what the tables give; a claim it refuses is
/// logged and answered with nothing, as the client sends no such claim. The client's check does
/// not test the bags, so a claim of an item the bags have no room for is sent: it is answered
/// with the 0x106 code 27 (a full bag) as a quest turn-in is, a marked guess, as the client holds
/// no answer for it, and nothing changes. A claim that passes is saved by the store, the item and
/// the credits with the milestone's bit, and the client is told when the store answers. A fault
/// of the server's own data (bags or an item it does not read, a track the tables give no reward
/// for, a currency it does not pay) is logged as an error; the bags not read end the connection
/// as the daily login's claim does.
fn reward_track_claim_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reward_id reward_id: Int,
  choice_index choice_index: Int,
) -> #(State, List(Out)) {
  let refused = fn(level, text) {
    #(state, [Log(level:, text: "the reward track claim: " <> text)])
  }
  let credits_held = currency.credits(currencies: state.currencies)
  case
    contract_track.claim(
      tables: rules.tables,
      owner: track_owner(state:),
      held: state.reward_tracks,
      reward_id:,
      choice_index:,
      credits_held:,
    )
  {
    Error(why) ->
      refused(
        case why {
          contract_track.NotJudged(..) | contract_track.CurrencyNotRead(..) ->
            LogError
          contract_track.NoSuchReward(..)
          | contract_track.NotSentToThisCharacter(..)
          | contract_track.AlreadyClaimed(..)
          | contract_track.CostNotReached(..)
          | contract_track.NoSuchChoice(..)
          | contract_track.ChoiceNotRead(..) -> LogWarning
        },
        contract_track.refusal_text(refusal: why),
      )
    Ok(claim) -> {
      let asked = fn(reward, grow) {
        asks_store(
          state:,
          request: store.Items(store.ClaimRewardTrack(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            expected_claimed_mask: claim.expected_mask,
            row: claim.row,
            reward:,
            credits_held:,
            credits_after: claim.credits_after,
          )),
          kind: character_ask.ClaimingRewardTrack(grow:, credits_held:),
        )
      }
      case claim.choice {
        contract_track.ChosenAccountItem(account_item_id:) ->
          asked(store.TrackAccountItem(account_item_id:), [])
        contract_track.ChosenItem(item2_id:, amount:) ->
          placed_item(
            state:,
            rules:,
            now:,
            seq: None,
            item2_id: Item2Id(item2_id),
            amount:,
            item_flags: 0,
            named: "the reward track claim",
            then: fn(placed) { asked(store.TrackItem(placed:), placed.grow) },
          )
      }
    }
  }
}

/// An item of a claim or a take placed in the bags, and `then` told where. No room is answered
/// with the 0x106 code 27 (a full bag) as a quest turn-in is, and nothing changes; an item the
/// tables do not read is logged as an error, and bags not read end the connection. `named` is
/// what the log calls the claim.
fn placed_item(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Option(Int),
  item2_id item2_id: Item2Id,
  amount amount: Int,
  item_flags item_flags: Int,
  named named: String,
  then then: fn(store.Placed) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  case inventory.size(items: state.items, tables: rules.tables) {
    Error(why) -> bags_not_read(state:, named:, why:)
    Ok(size) ->
      case
        item_placement.place(
          tables: rules.tables,
          items: state.items,
          size:,
          item2_id:,
          amount:,
          item_flags:,
          unix_ms: step.unix_milliseconds(now:),
        )
      {
        Error(item_placement.NoRoom) ->
          settled_or_written(
            state:,
            seq:,
            before: [],
            frames: [
              character_frame.generic_error_frame(
                code: inventory.inventory_full,
              ),
            ],
            told: quiet,
            copied: [],
          )
        Error(item_placement.Unread(text:)) ->
          settled_or_written(
            state:,
            seq:,
            before: [
              Log(
                level: LogError,
                text: named <> ": the item is not read: " <> text,
              ),
            ],
            frames: [],
            told: quiet,
            copied: [],
          )
        Ok(#(placed, _)) -> then(placed)
      }
  }
}

/// Bags the server cannot read end the connection, as the daily login's claim does.
fn bags_not_read(
  state state: State,
  named named: String,
  why why: inventory.Refusal,
) -> #(State, List(Out)) {
  #(state, [
    Ends(
      level: LogError,
      text: named
        <> ", whose bags are not read: "
        <> inventory.describe(refusal: why),
    ),
  ])
}

/// The tracks held with the row of its track put first in place of the one held.
fn with_reward_track(
  tracks tracks: List(store.HeldRewardTrack),
  row row: store.HeldRewardTrack,
) -> List(store.HeldRewardTrack) {
  [
    row,
    ..list.filter(tracks, fn(held) {
      held.reward_track_id != row.reward_track_id
    })
  ]
}

/// The store answered a reward track claim. Saved: the item joins the bags, or the entry the
/// account's inventory, the credits and the track's row are held as saved, and the client is told
/// the item or the entry, the credits when they rose and the track's state. A bit another sitting
/// stored first leaves the bags and the credits alone: the stored row is held and sent. A claim the
/// store did not save ends the connection, the state kept.
fn reward_track_claim_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  grow grow: List(store.StackGrowth),
  credits_held credits_held: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let with_row = fn(state: State, row: store.HeldRewardTrack) {
    State(
      ..state,
      reward_tracks: with_reward_track(tracks: state.reward_tracks, row:),
    )
  }
  case answer {
    store.RewardTrackClaimed(
      made:,
      credits:,
      row:,
      held_items:,
      account_currencies:,
    ) -> {
      let #(state, added) =
        account_items_added(
          state: State(
            ..with_row(state, row),
            currencies: currency.with_amount(
              currencies: state.currencies,
              currency_type_id: currency.credits_type,
              total: credits,
            ),
          ),
          rules:,
          added: held_items,
          account_currencies:,
        )
      claim_saved(
        state:,
        now:,
        seq: None,
        grow:,
        made:,
        frames: contract_track.claimed_frames(
          tables: rules.tables,
          grow:,
          made:,
          added:,
          credits_before: credits_held,
          credits_after: credits,
          row:,
          now_unix_ms: step.unix_milliseconds(now:),
        ),
      )
    }
    store.RewardTrackAlreadyClaimed(row:) -> {
      let #(state, told) =
        event_outs(
          state: with_row(state, row),
          told: Told(..quiet, frames: [contract_track.progress_frame(row:)]),
        )
      #(state, told)
    }
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      items_answer_ends(
        state:,
        named: "the claim of a reward track milestone",
        answer:,
        held: "the bags, the credits or the track's mask",
        asked: "a reward track claim",
      )
  }
}

/// The client's 0x06B2 for a path, decided by `path_window.decide_change` against the combat
/// fact the unit forwarded with it, the character's path, mask, time of its last change and
/// Service Token total, at the rule's time. A path the client never asks for is logged and
/// answered with nothing, a refusal is one 0x06B3 with the code, and an allowed change asks the
/// store to write the path and the time (and the fee, when one is paid) together, the intent
/// staying unsettled until the answer.
fn path_change_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: path_change_request.PathChangeRequest,
) -> #(State, List(Out)) {
  case path_window.change_terms(tables: rules.tables) {
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the path change's terms, GameFormula row "
          <> int.to_string(path_window.change_formula)
          <> ", are missing from the tables",
      ),
    ])
    Ok(terms) ->
      path_change_decided(
        state:,
        rules:,
        seq:,
        place: facts.place,
        decision: path_window.decide_change(
          terms:,
          path: request.path,
          pays_to_skip_cooldown: request.pays_to_skip_cooldown != 0,
          in_combat: facts.life.in_combat,
          current_path: state.loaded.path,
          unlocked_paths: state.unlocked_paths,
          changed_at: state.path_changed_at,
          tokens: path_window.tokens_held(
            account_currencies: state.account_currencies,
          ),
          now: step.unix_milliseconds(now:),
        ),
      )
  }
}

/// The outs of the decision on a path change.
fn path_change_decided(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  place place: start_place.Place,
  decision decision: path_window.ChangeDecision,
) -> #(State, List(Out)) {
  case decision {
    path_window.ChangeIgnored(text:) -> intent_dropped(state:, seq:, text:)
    path_window.ChangeRefused(code:) ->
      intent_refused(
        state:,
        seq:,
        frame: path_window.change_result_frame(result: code),
      )
    path_window.ChangeAsks(change:) ->
      asks_store(
        state:,
        request: store.Items(store.ChangePath(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          held_path: change.held_path,
          path_after: change.path_after,
          unlocked_paths: change.unlocked_paths,
          held_changed_at: change.held_changed_at,
          changed_at_after: change.changed_at_after,
          account_currency_type_id: path_window.service_token_type,
          fee: change.fee,
          held: change.held,
          after: change.after,
        )),
        kind: character_ask.Changing(change:, seq:, place:),
      )
  }
}

/// The store answered a path change. `CurrencySet` is the total the account holds after a paid
/// change's debit and `ItemsSaved` a free change's write, and each answers only its own kind of
/// change: the character's path, the time of its change and (when paid) the snapshot take it, the
/// unit is given the new path, and the intent settles when the unit applied it, with 0x06B3, the
/// new total when a fee was paid, 0x06BC with the new path, and the path log of the zone the
/// character stands in, as at the world entry. The client's next frame waits for that, so a cast
/// it sends next is decided by a unit that holds the new path, and the unit's sight was rechecked
/// in the step that applied it. A request that found the
/// login or the held state changed, that the database refused, or that the store answered as it
/// answers the other kind of change, ends the connection with the path, the time and the tokens
/// kept, because the client holds what the character held when it asked and no frame repairs it.
fn change_answered(
  state state: State,
  rules rules: Rules,
  change change: path_window.Change,
  seq seq: Int,
  place place: start_place.Place,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let named = path_window.change_named(change:)
  let saved = fn(change: path_window.Change, account_currencies) {
    let paths =
      path_log.entry(
        tables: rules.tables,
        path: change.path_after,
        world_id: start_place.world_id(place),
        world_zone_id: start_place.world_zone_id(place),
        faction: state.loaded.faction_id,
        held: set.new(),
        stored: state.path_book.rows,
      )
    let #(copied, out, wait) =
      copy_sent(
        state: bounties_judged(
          rules:,
          state: State(
            ..state,
            loaded: store.Character(..state.loaded, path: change.path_after),
            path_book: path_mission.Book(
              ..state.path_book,
              held: paths.held,
              current: path_log.current_episode(paths:),
            ),
            path_changed_at: Some(change.changed_at_after),
            account_currencies:,
          ),
        ),
        change: PathChanged(path: change.path_after),
        before: [],
      )
    intent_settled(
      state: copied,
      seq:,
      before: [out],
      frames: path_window.change_saved_frames(
        change:,
        experience: state.path_experience,
        path_log: path_log.frames(paths:),
      ),
      told: quiet,
      copied: [wait],
    )
  }
  let paid = store.path_change_paid(fee: change.fee)
  case answer {
    store.CurrencySet(amount:) if paid ->
      saved(
        path_window.Change(..change, after: amount),
        account_currency.saved_total(
          account_currencies: state.account_currencies,
          account_currency_type_id: path_window.service_token_type,
          amount:,
        ),
      )
    store.ItemsSaved if !paid -> saved(change, state.account_currencies)
    store.CurrencySet(..)
    | store.ItemsSaved
    | store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) ->
      items_answer_ends(
        state:,
        named:,
        answer:,
        held: "the path, the time or the tokens",
        asked: "a path change",
      )
  }
}

/// The unit bound the player at the bind point `bind_point_id`: the id the character holds is
/// already its own, and the client never offers it (`interaction.kind_4.offer`), so it asks
/// nothing and writes nothing; any other is saved by the store first, in the next save number of
/// the login's epoch, and told on its answer (`bind_answered`).
fn bind_taken(
  state state: State,
  rules rules: Rules,
  bind_point_id bind_point_id: Int,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: bind_point_id == state.bind_point_id,
    return: #(state, []),
  )
  let #(saves, save_sequence) = character.next_save(saves: state.saves)
  asks_store(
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
fn bind_answered(
  state state: State,
  bind_point_id bind_point_id: Int,
  answer answer: store.BindAnswer,
) -> #(State, List(Out)) {
  let named = "the bind point " <> int.to_string(bind_point_id)
  case answer {
    store.BindSaved -> {
      let #(state, written) =
        writing(state: State(..state, bind_point_id:), frames: [
          character_frame.bind_point_frame(bind_point_id:),
          ability_book_frame.recall_item_repeated(),
        ])
      #(state, [ToUnit(unit_message.BindHeld(from: state.address)), ..written])
    }
    store.BindNotHeld -> #(state, [
      not_held_log(
        named: "the bind at " <> named,
        holder: "a later login or a newer save",
      ),
    ])
    store.BindRefused(constraint:) -> #(state, [
      refused_log(named:, constraint:, undone: "bound"),
    ])
  }
}

/// A development command's `!currency`: the info line, then the store is asked to set the
/// total.
fn currency_chosen(
  state state: State,
  rules rules: Rules,
  currency_type_id currency_type_id: Int,
  amount amount: Int,
) -> #(State, List(Out)) {
  let held = currency.held(currencies: state.currencies, currency_type_id:)
  grant_asked(
    state:,
    grant: dev_command.Grant(currency_type_id:, held:),
    amount:,
    request: store.SetCurrency(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      currency_type_id:,
      held:,
      after: amount,
    ),
  )
}

/// A development command's `!currency account`: the info line, then the store is asked to set
/// the account's total, with the total the snapshot holds as the fence. The snapshot takes the
/// new total only from the answer (`grant_answered`).
fn account_currency_chosen(
  state state: State,
  rules rules: Rules,
  account_currency_type_id account_currency_type_id: Int,
  total total: Int,
) -> #(State, List(Out)) {
  let held =
    account_currency.held(
      account_currencies: state.account_currencies,
      account_currency_type_id:,
    )
  grant_asked(
    state:,
    grant: dev_command.AccountGrant(account_currency_type_id:, held:),
    amount: total,
    request: store.SetAccountCurrency(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      account_currency_type_id:,
      held:,
      after: total,
    ),
  )
}

/// The ask both currency commands make: the info line with the command's name, the total it
/// asks for and the total held, then the store is asked with that held total as the fence.
fn grant_asked(
  state state: State,
  grant grant: dev_command.Grant,
  amount amount: Int,
  request request: store.ItemsRequest,
) -> #(State, List(Out)) {
  let held = grant.held
  let #(state, asked) =
    asks_store(
      state:,
      request: store.Items(request),
      kind: character_ask.Granting(grant:),
    )
  #(state, [
    Log(
      level: LogInfo,
      text: "dev command "
        <> dev_command.named(grant:)
        <> " "
        <> int.to_string(amount)
        <> ": held "
        <> int.to_string(held),
    ),
    ..asked
  ])
}

/// The store is asked to settle the character on the Skyplot property, with the epoch of its
/// login as the fence. The residence is the character's only at the answer.
fn settle_asked(
  state state: State,
  rules rules: Rules,
  asker asker: character_ask.SettleAsker,
) -> #(State, List(Out)) {
  asks_store(
    state:,
    request: store.Residence(store.SettleCharacter(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      housing_property_info_id: skyplot_property.skyplot(tables: rules.tables).property_id,
    )),
    kind: character_ask.Settling(asker:),
  )
}

/// A development command's `!settle`: the info line, then the settle is asked
/// (`settle_answered` reads its answer).
fn settle_chosen(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  let #(state, asked) =
    settle_asked(state:, rules:, asker: character_ask.DevCommand)
  #(state, [Log(level: LogInfo, text: "dev command !settle"), ..asked])
}

/// The store's answer to the settle a housing quest asked. The residence is the character's and
/// the client is sent its housing basics (0x010E), which make it take the player as a
/// homeowner. A character a later login holds, or a property the database refused, changes
/// nothing: it is logged, and play goes on; the next login asks again.
fn home_answered(
  state state: State,
  answer answer: store.ResidenceAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.ResidenceSettled(residence:)
    | store.ResidenceAlreadySettled(residence:) ->
      writing(state: State(..state, residence: Some(residence)), frames: [
        world_entry.housing_basics_frame(residence, level: state.privacy),
      ])
    store.PrivacySaved -> panic as "a settle was answered as a privacy save"
    store.ResidenceNotHeld -> #(state, [
      Log(
        level: LogWarning,
        text: "the home of a housing quest was not saved: a later login or a newer save holds the character",
      ),
    ])
    store.ResidenceRefused(constraint:) -> #(state, [
      Log(
        level: LogError,
        text: "the home of a housing quest was refused by the constraint "
          <> constraint
          <> "; nothing was saved",
      ),
    ])
  }
}

/// A development command's `!title`: the grant of the CharacterTitle `title_id`
/// (`title_grant.decide`). A title that is granted is asked of the store, with the epoch of the
/// login as the fence, and is the character's only at the answer (`titles_answered`). A title
/// the character holds and one the table lacks change nothing, and are not asked
/// of the store, and are told on one system line.
fn title_chosen(
  state state: State,
  rules rules: Rules,
  now now: Now,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  let info = Log(level: LogInfo, text: "dev command !title")
  let told = command_told(state:, info:, text: _)
  let named = "title " <> int.to_string(title_id)
  case
    title_grant.decide(tables: rules.tables, owned: state.titles, title_id:)
  {
    title_grant.Granted -> {
      let #(state, asked) =
        title_save_asked(
          state:,
          rules:,
          title_id:,
          received_unix_seconds: step.unix_seconds_of(now:),
          source: character_ask.ByDevCommand,
        )
      #(state, [info, ..asked])
    }
    title_grant.AlreadyOwned -> told(named <> " is already held")
    title_grant.NoSuchTitle -> told(named <> " is no title")
  }
}

/// A development command that changes nothing: its info log and the one system line that says why.
fn command_told(
  state state: State,
  info info: Out,
  text text: String,
) -> #(State, List(Out)) {
  let #(state, written) =
    writing(state:, frames: [chat.system_line_frame(text:)])
  #(state, [info, ..written])
}

/// The ask that saves the title `title_id` for the character, with the epoch of the login as the
/// fence: the title is the character's only at the answer.
fn title_save_asked(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
  received_unix_seconds received_unix_seconds: Int,
  source source: character_ask.TitleSource,
) -> #(State, List(Out)) {
  asks_store(
    state:,
    request: store.Titles(store.SaveTitle(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      title_id:,
      received_unix_seconds:,
    )),
    kind: character_ask.SavingTitle(title_id:, received_unix_seconds:, source:),
  )
}

/// The ask for the first of the titles an earn owes that the character still does not own (the
/// others wait behind it, `ByAchievement`), or nothing when none is left: a title an earlier answer
/// saved, or one a table no longer holds, is skipped.
fn titles_asked(
  state state: State,
  rules rules: Rules,
  titles titles: List(Int),
  received_unix_seconds received_unix_seconds: Int,
) -> #(State, List(Out)) {
  case titles {
    [] -> #(state, [])
    [title_id, ..rest] ->
      case
        title_grant.decide(tables: rules.tables, owned: state.titles, title_id:)
      {
        title_grant.Granted ->
          title_save_asked(
            state:,
            rules:,
            title_id:,
            received_unix_seconds:,
            source: character_ask.ByAchievement(then: rest),
          )
        title_grant.AlreadyOwned | title_grant.NoSuchTitle ->
          titles_asked(state:, rules:, titles: rest, received_unix_seconds:)
      }
  }
}

/// The store's answer to the save of a granted title. A title the store saved, or one an earlier
/// save whose answer was not seen stored, is the character's now: the client is sent it in
/// 0x18A, and a development command's grant adds one system line. A character a later login
/// holds, or a value the database refused, changes nothing: it is logged (a command's grant also
/// tells the player), and play goes on. A title an earn owes goes on to the next one the earn
/// owes, except after a later login holds the character, which refuses every save that follows.
fn titles_answered(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
  received_unix_seconds received_unix_seconds: Int,
  source source: character_ask.TitleSource,
  answer answer: store.TitlesAnswer,
) -> #(State, List(Out)) {
  let named = "title " <> int.to_string(title_id)
  let by_command = source == character_ask.ByDevCommand
  let next = fn(state: State, outs: List(Out)) {
    case source {
      character_ask.ByAchievement(then:) -> {
        let #(state, asked) =
          titles_asked(state:, rules:, titles: then, received_unix_seconds:)
        #(state, list.append(outs, asked))
      }
      character_ask.ByDevCommand -> #(state, outs)
    }
  }
  let not_saved = fn(log: Out) {
    case by_command {
      True -> {
        let #(state, written) =
          writing(state:, frames: [
            chat.system_line_frame(text: named <> " was not saved"),
          ])
        #(state, [log, ..written])
      }
      False -> #(state, [log])
    }
  }
  let granted = fn() {
    let #(state, written) =
      writing(
        state: State(
          ..state,
          titles: title_grant.with_title(
            owned: state.titles,
            title_id:,
            received_unix_seconds:,
          ),
        ),
        frames: list.append(
          [character_frame.owned_title_frame(title_id:)],
          case by_command {
            True -> [chat.system_line_frame(text: named <> " granted")]
            False -> []
          },
        ),
      )
    next(state, written)
  }
  let grant_named = "the grant of the " <> named
  case answer {
    store.TitleSaved | store.TitleAlreadyStored -> granted()
    store.TitleNotHeld ->
      not_saved(case by_command {
        True ->
          Log(
            level: LogWarning,
            text: "dev command !title saved nothing: a later login or a newer save holds the character",
          )
        False -> not_held_log(named: grant_named, holder: "a later login")
      })
    store.TitleRefused(constraint:) -> {
      let #(state, outs) =
        not_saved(case by_command {
          True ->
            Log(
              level: LogError,
              text: "dev command !title was refused by the constraint "
                <> constraint
                <> "; nothing was saved",
            )
          False -> refused_log(named: grant_named, constraint:, undone: "saved")
        })
      next(state, outs)
    }
    store.TitleNotOwned ->
      not_saved(Log(
        level: LogError,
        text: "the store answered the save of "
          <> named
          <> " as not owned, which it never answers here; nothing changes",
      ))
  }
}

/// A development command's `!title revoke` (`title_grant.revocation`): a title the character
/// owns and that is not revoked is asked of the store, with the epoch of the login as the fence,
/// and is revoked only at the answer (`title_revoke_answered`). A title the character does not
/// own, or has revoked already, is not asked of the store and is told on one system line.
fn title_revoked(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  let info = Log(level: LogInfo, text: "dev command !title revoke")
  let named = "title " <> int.to_string(title_id)
  let told = command_told(state:, info:, text: _)
  case title_grant.revocation(owned: state.titles, title_id:) {
    title_grant.Revokes -> {
      let #(state, asked) =
        asks_store(
          state:,
          request: store.Titles(store.RevokeTitle(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            title_id:,
          )),
          kind: character_ask.RevokingTitle(title_id:),
        )
      #(state, [info, ..asked])
    }
    title_grant.NotOwned -> told(named <> " is not held")
    title_grant.AlreadyRevoked -> told(named <> " is already revoked")
  }
}

/// The store's answer to the revoke of a title. A flag the store set, or one an earlier revoke
/// whose answer was not seen had set, marks the entry revoked: the client is sent 0x18A with the
/// revoked bit, then one system line. A character a later login holds, a title the store has no
/// row for, or a value the database refused changes nothing: it is logged and told on one line.
fn title_revoke_answered(
  state state: State,
  title_id title_id: Int,
  answer answer: store.TitlesAnswer,
) -> #(State, List(Out)) {
  let named = "title " <> int.to_string(title_id)
  let revoke_named = "the revoke of the " <> named
  let not_revoked = fn(log: Out) {
    let #(state, written) =
      writing(state:, frames: [
        chat.system_line_frame(text: named <> " was not revoked"),
      ])
    #(state, [log, ..written])
  }
  case answer {
    store.TitleSaved | store.TitleAlreadyStored ->
      writing(
        state: State(
          ..state,
          titles: title_grant.with_revoked(owned: state.titles, title_id:),
        ),
        frames: [
          character_frame.revoked_title_frame(title_id:),
          chat.system_line_frame(text: named <> " revoked"),
        ],
      )
    store.TitleNotHeld ->
      not_revoked(not_held_log(named: revoke_named, holder: "a later login"))
    store.TitleNotOwned ->
      not_revoked(Log(
        level: LogWarning,
        text: revoke_named
          <> " changed nothing: the store holds no row of the title, which the character owns",
      ))
    store.TitleRefused(constraint:) ->
      not_revoked(refused_log(
        named: revoke_named,
        constraint:,
        undone: "revoked",
      ))
  }
}

/// The player picked the title `title_id` in the character window (0x078E): a title the character
/// may show and does not show already is asked of the store, with the epoch of the login as the
/// fence, and is shown only at the answer (`title_show_answered`).
fn title_show_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  let named = "title " <> int.to_string(title_id)
  case
    title_grant.can_show(
      tables: rules.tables,
      owned: state.titles,
      title_id:,
      now_unix_seconds: step.unix_seconds_of(now:),
    )
  {
    False -> #(state, [
      Log(
        level: LogWarning,
        text: "the client chose the shown "
          <> named
          <> ", which the character may not show; nothing is saved",
      ),
    ])
    // Marked guess: the title shown already is not saved again and no copy goes.
    True if title_id == state.loaded.shown_title_id -> #(state, [])
    True ->
      asks_store(
        state:,
        request: store.Titles(store.SaveShownTitle(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          title_id:,
        )),
        kind: character_ask.SavingShownTitle(title_id:),
      )
  }
}

/// The store's answer to the save of a title the player picked: the title is the character's
/// shown title and the unit is copied it, or nothing changes and the answer is logged. The
/// character sends no frame: the unit writes 0x189 when it applies the copy.
fn title_show_answered(
  state state: State,
  title_id title_id: Int,
  answer answer: store.TitlesAnswer,
) -> #(State, List(Out)) {
  let named = "the shown title " <> int.to_string(title_id)
  let nothing = fn(level, text) { #(state, [Log(level:, text:)]) }
  case answer {
    store.TitleSaved -> {
      let #(state, out, _) =
        copy_sent(
          state: State(
            ..state,
            loaded: store.Character(..state.loaded, shown_title_id: title_id),
          ),
          change: TitleChanged(title_id:),
          before: [],
        )
      #(state, [out])
    }
    store.TitleNotHeld ->
      nothing(
        LogWarning,
        "the save of "
          <> named
          <> " saved nothing: a later login or a newer save holds the character",
      )
    store.TitleRefused(constraint:) ->
      nothing(
        LogError,
        "the save of "
          <> named
          <> " was refused by the constraint "
          <> constraint
          <> "; nothing was saved",
      )
    store.TitleAlreadyStored ->
      nothing(
        LogError,
        "the store answered the save of "
          <> named
          <> " as stored already, which it never answers here; nothing changes",
      )
    store.TitleNotOwned ->
      nothing(
        LogError,
        "the store answered the save of "
          <> named
          <> " as not owned, which it never answers here; nothing changes",
      )
  }
}

/// A development command's `!pathxp`: the gain on the active path (`path_gain.add`). A gain that
/// adds nothing leaves the state as it was and says why on one system line; one that adds is
/// held as the character's totals, which the next place save and quest turn-in carry to the
/// store and the next 0x6BC shows, and the client is sent the new total in 0x1AA, then one
/// system line with the total and the level the client works out from it.
fn path_gain_chosen(
  state state: State,
  rules rules: Rules,
  amount amount: Int,
) -> #(State, List(Out)) {
  let path = state.loaded.path
  case
    path_gain.add(
      tables: rules.tables,
      path:,
      held: state.path_experience,
      amount:,
    )
  {
    path_gain.AddedNothing(reason:) ->
      writing(state:, frames: [
        chat.system_line_frame(
          text: "!pathxp adds nothing: "
          <> nothing_said(reason:, path:, amount:),
        ),
      ])
    path_gain.Added(path_experience:, total:) -> {
      let path_rewards = path_reward.to_look(owing: state.path_rewards)
      writing(State(..state, path_experience:, path_rewards:), [
        character_frame.path_experience_frame(total:),
        chat.system_line_frame(
          text: "path experience "
          <> int.to_string(total)
          <> ", path level "
          <> int.to_string(path_gain.level_of(
            tables: rules.tables,
            path:,
            total:,
          )),
        ),
      ])
    }
  }
}

/// Why a `!pathxp` added nothing, in the words of its system line.
fn nothing_said(
  reason reason: path_gain.Nothing,
  path path: Int,
  amount amount: Int,
) -> String {
  case reason {
    path_gain.AmountIsNotPositive -> "the amount is " <> int.to_string(amount)
    path_gain.PathIsAtItsHighestLevel ->
      "the path is at its highest level, "
      <> int.to_string(path_gain.highest_level)
    path_gain.PathIsNotOneOfTheFour ->
      "the character's path, "
      <> int.to_string(path)
      <> ", is none of the client's four"
  }
}

/// The store's answer to a `!settle`. A residence the store made, or the one the character
/// already held, is the character's now and told on one system line; the client is sent its
/// housing basics at the next join (`world_entry`). A character a later login holds, or a
/// property the database refused, changes nothing: it is logged and told on one system line,
/// and play goes on.
fn settle_answered(
  state state: State,
  answer answer: store.ResidenceAnswer,
) -> #(State, List(Out)) {
  let held_line = fn(residence: store.HeldResidence, ending: String) {
    "residence "
    <> int.to_string(residence.residence_id)
    <> " on property "
    <> int.to_string(residence.housing_property_info_id)
    <> " "
    <> ending
  }
  let not_saved = fn(log: Out) {
    let #(state, written) =
      writing(state:, frames: [
        chat.system_line_frame(text: "!settle saved nothing"),
      ])
    #(state, [log, ..written])
  }
  case answer {
    store.ResidenceSettled(residence:) ->
      writing(state: State(..state, residence: Some(residence)), frames: [
        chat.system_line_frame(text: held_line(residence, "settled")),
      ])
    store.ResidenceAlreadySettled(residence:) ->
      writing(state: State(..state, residence: Some(residence)), frames: [
        chat.system_line_frame(text: held_line(residence, "was already settled")),
      ])
    store.PrivacySaved -> panic as "a settle was answered as a privacy save"
    store.ResidenceNotHeld ->
      not_saved(Log(
        level: LogWarning,
        text: "dev command !settle saved nothing: a later login or a newer save holds the character",
      ))
    store.ResidenceRefused(constraint:) ->
      not_saved(Log(
        level: LogError,
        text: "dev command !settle was refused by the constraint "
          <> constraint
          <> "; nothing was saved",
      ))
  }
}

/// Whether the player is paused, or camps or ends from the pull of its unit's report on: nothing
/// is asked for it then.
fn stay_held(state state: State) -> Bool {
  let pulls_to_leave = case state.pulling {
    Some(character.Pulling(then: after_save.Camped, ..))
    | Some(character.Pulling(then: after_save.Leaving(..), ..)) -> True
    Some(character.Pulling(then: after_save.Playing, ..))
    | Some(character.Pulling(then: after_save.Rejoining(..), ..))
    | None -> False
  }
  state.paused || pulls_to_leave || save_held(state:)
}

/// The item expiry timer fired: the first held item whose moment has come is deleted as the
/// player's own delete is, with the reason Expired. A firing before the earliest moment, or
/// after the item left, only starts the timer again. A paused player is asked nothing, as the
/// claim made again starts the timer, and neither is one who camps or leaves, from the pull of the
/// unit's report on: the delete would take its time from the end's, and the next entry's load
/// deletes the item (`delete_expired_character_items.sql`).
fn expiring(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  use <- bool.guard(when: stay_held(state:), return: #(state, []))
  case
    item_expiry.due(
      items: state.items,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    [] -> refunds_closed(state:, now:)
    [item, ..] -> {
      let moving = inventory.expiring(items: state.items, item:)
      asks_store(
        state:,
        request: inventory.request(
          moving:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.MovingItem(moving:, facts:, seq: None),
      )
    }
  }
}

/// The item timer fired with no item run out: each stack whose refund window has ended and
/// whose bit 3 is clear gets bit 3, held in memory only, and the unit is given the items with
/// one 0x567 for each (`item_refund.closed_at`); nothing is written, since the sale and the
/// load read the end moment. A firing that finds none only starts the timer again.
fn refunds_closed(state state: State, now now: Now) -> #(State, List(Out)) {
  let #(items, closed) =
    item_refund.closed_at(
      items: state.items,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  case closed {
    [] -> #(state, items_restarted(items: state.items, now:))
    _ -> {
      let #(state, copied, _) =
        items_copied(
          state: State(..state, items:),
          items:,
          before: list.map(closed, fn(item) {
            inventory.item_flags_changed_frame(
              guid: item.item_guid,
              item_flags: item.words.item_flags,
            )
          }),
        )
      #(state, list.append(copied, items_restarted(items:, now:)))
    }
  }
}

/// The item timer set a save period later, after a delete of an item that ran out that left the
/// item held: it is asked again, and cannot spin. The timer is cancelled first, as in
/// `items_restarted`.
fn items_asked_later() -> List(Out) {
  [
    MovesDeadline(timer: OfItems, move: deadline_timer.CancelDeadlineTimer),
    MovesDeadline(
      timer: OfItems,
      move: deadline_timer.StartDeadlineTimer(
        after_ms: place_save.save_period_ms,
      ),
    ),
  ]
}

/// The timer for the earliest moment of `items`, started again by a firing: the timer that fired
/// is not running, but a change made while the firing was held may have started it, so the timer
/// is cancelled first (starting a timer that runs ends the connection).
fn items_restarted(items items: List(HeldItem), now now: Now) -> List(Out) {
  [
    MovesDeadline(timer: OfItems, move: deadline_timer.CancelDeadlineTimer),
    ..items_timer(before: [], after: items, now:)
  ]
}

/// The moves of the item expiry timer for the items going from `before` to `after`.
fn items_timer(
  before before: List(HeldItem),
  after after: List(HeldItem),
  now now: Now,
) -> List(Out) {
  list.map(
    item_expiry.timer_moved(
      before:,
      after:,
      now_unix_ms: step.unix_milliseconds(now:),
    ),
    fn(move) { MovesDeadline(timer: OfItems, move:) },
  )
}

/// The unit is given the items the character holds, with the frames `before` for it to write
/// first.
fn items_copied(
  state state: State,
  items items: List(HeldItem),
  before before: List(Frame),
) -> #(State, List(Out), List(Wait)) {
  let state =
    State(..state, trade: trade.offered_sent(trade: state.trade, items:))
  let #(state, out, wait) =
    copy_sent(
      state:,
      change: ItemsChanged(
        items:,
        answered: state.spend_answered,
        schematics: state.schematics,
        generic_unlocks: set.from_list(state.generic_unlocks),
        collected: state.collected,
        offered: trade.offered(trade: state.trade, items:),
      ),
      before:,
    )
  #(state, [out], [wait])
}

/// The set with the recipes the client learns for itself at the book's tiers, after the book
/// changed, and whether that added one: the set is derived from the book and never stored, and
/// the unit's copy of it must follow (`items_copied`).
fn auto_recipes_joined(
  state state: State,
  rules rules: Rules,
) -> #(State, Bool) {
  let held =
    set.union(
      state.schematics,
      tradeskill_book.auto_recipes(
        book: state.tradeskills,
        tables: rules.tables,
      ),
    )
  #(
    State(..state, schematics: held),
    set.size(held) != set.size(state.schematics),
  )
}

/// The unit is given what the worn items give at the character's level when that is not what it
/// was last given.
fn gear_copied(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out), List(Wait)) {
  let worn =
    gear.of_items(
      tables: rules.tables,
      items: state.items,
      level: state.loaded.level,
    )
  case worn == state.gear {
    True -> #(state, [], [])
    False -> {
      let #(state, out, wait) =
        copy_sent(state:, change: GearChanged(gear: worn), before: [])
      #(State(..state, gear: worn), [out], [wait])
    }
  }
}

/// The unit's `Spend`: the character looks up the item it holds under `item_guid`, applies
/// the spend rule to it (`item_charge.spend`) and asks the store (`Spending`). An item it no
/// longer holds, or one the rule spends nothing from, is answered with the true copy at once
/// (the unit writes the item's true frame): nothing is charged. A `ref` at or below
/// `spend_answered` is a bug of the unit and ends the connection.
fn spend_taken(
  state state: State,
  rules rules: Rules,
  ref ref: Int,
  item_guid item_guid: Int,
  facts facts: unit_facts.Facts,
  gives gives: ItemGives,
) -> #(State, List(Out)) {
  let held = item_lookup.held_with_guid(items: state.items, guid: item_guid)
  case ref > state.spend_answered, held {
    False, _ -> #(state, [
      Breaks(
        text: "the unit numbered a spend "
        <> int.to_string(ref)
        <> " at or below the last one answered, "
        <> int.to_string(state.spend_answered),
      ),
    ])
    True, None ->
      spend_unwritten(
        state:,
        ref:,
        why: "the character no longer holds the item "
          <> int.to_string(item_guid)
          <> ": its use is not charged",
      )
    True, Some(item) -> spend_asked(state:, rules:, ref:, item:, facts:, gives:)
  }
}

/// The spend of the item the character holds: the store is asked, unless the row takes nothing
/// or the character holds every mount the item gives. The unit refuses such an item at its
/// press; one pressed before the unit heard of the mount arrives here, and stays. No item gives
/// a mount the character holds beside one it lacks, or one mount twice: each of the 314 item
/// spells that give a mount gives one (`mount_unlock_rows_test`).
fn spend_asked(
  state state: State,
  rules rules: Rules,
  ref ref: Int,
  item item: HeldItem,
  facts facts: unit_facts.Facts,
  gives gives: ItemGives,
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(
    when: ability_book.holds_every(
      collected: state.collected,
      spell4_ids: gives.collected,
    ),
    return: fn() {
      spend_unwritten(
        state:,
        ref:,
        why: "the item "
          <> int.to_string(item.item_guid)
          <> " gives only mounts the character holds: its use is not charged",
      )
    },
  )
  case spend_of_row(tables: rules.tables, item:) {
    Error(error) -> #(state, [
      Breaks(
        text: "the item row of the spend of the item "
        <> int.to_string(item.item_guid)
        <> " is missing: "
        <> string.inspect(error),
      ),
    ])
    Ok(spend) -> {
      case
        item_charge.request(
          spend:,
          item:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          gives:,
        )
      {
        Some(request) ->
          asks_store(
            state:,
            request:,
            kind: character_ask.Spending(ref:, item:, spend:, facts:, gives:),
          )
        None ->
          spend_unwritten(
            state:,
            ref:,
            why: "the item "
              <> int.to_string(item.item_guid)
              <> " spends nothing: its use is not charged",
          )
      }
    }
  }
}

/// What one use of `item` spends, by the item's row.
fn spend_of_row(
  tables tables: table_store.Tables,
  item item: HeldItem,
) -> Result(item_charge.Spend, item_property.ItemPropertyError) {
  use stack_limit <- result.try(item_property.stack_limit(
    tables:,
    item2_id: item.item2_id.value,
  ))
  use max_charges <- result.map(item_property.max_charges(
    tables:,
    item2_id: item.item2_id.value,
  ))
  item_charge.spend(item:, stack_limit:, max_charges:)
}

/// A spend the character answers without a write: the items as they are, in a copy that names
/// `ref`, and a warning with `why`.
fn spend_unwritten(
  state state: State,
  ref ref: Int,
  why why: String,
) -> #(State, List(Out)) {
  let state = State(..state, spend_answered: ref)
  let #(state, copied, _) = items_copied(state:, items: state.items, before: [])
  #(state, [Log(level: LogWarning, text: why), ..copied])
}

/// The store's answer to the spend of `ref`: `ItemsSaved` lowers or removes the item in the
/// character's items; `ItemsNotSaved` and `SaveRefused` leave them and log. Each sets
/// `spend_answered` to `ref` and sends the items copy that names it (no frame of its own), then
/// what the held items now open for the objectives, the gear copy and the item expiry timer.
/// An answer that is none of a spend's ends the connection; a store that failed never reaches
/// here, the table ends the connection with reason 8 and the charge stays.
fn spend_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  ref ref: Int,
  item item: HeldItem,
  spend spend: item_charge.Spend,
  facts facts: unit_facts.Facts,
  gives gives: ItemGives,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let what =
    "the spend of a charge of the item " <> int.to_string(item.item_guid)
  let answered = fn(state, items, logs, frames) {
    items_left(
      state:,
      rules:,
      now:,
      facts:,
      seq: None,
      left: ItemsLeft(
        logs:,
        frames:,
        items:,
        currencies: state.currencies,
        buyback: state.buyback,
        spend_answered: Some(ref),
        timer: fn(held) { items_timer(before: state.items, after: held, now:) },
      ),
    )
  }
  case answer {
    store.ItemsSaved -> {
      let #(taught, logs, frames) =
        recipes_taught(state:, rules:, teaches: gives.recipes, because: what)
      let #(given, broken, mounts) =
        mounts_gained(
          state: taught,
          rules:,
          spell4_ids: gives.collected,
          because: what,
        )
      let #(spent, outs) =
        answered(
          achievements_owed_by(state: given, rules:, subjects: [
            achievement_earn.ItemUsed(item.item2_id.value),
          ]),
          item_charge.spent(items: state.items, item:, spend:).0,
          list.append(logs, broken),
          list.append(frames, mounts),
        )
      let #(opened, told) =
        action_sets_opened(state: spent, rules:, sets: gives.action_sets)
      #(opened, list.append(outs, told))
    }
    store.ItemsNotSaved ->
      answered(
        state,
        state.items,
        [
          Log(
            level: LogWarning,
            text: what
              <> ": a later login holds the character, or the item is not as the server holds it",
          ),
        ],
        [],
      )
    store.SaveRefused(constraint:) ->
      answered(
        state,
        state.items,
        [
          Log(
            level: LogError,
            text: what
              <> ": the store refused the change by the constraint "
              <> constraint,
          ),
        ],
        [],
      )
    store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) -> #(state, [
      Ends(
        level: LogError,
        text: what <> ": the answer is none a spend asked for",
      ),
    ])
  }
}

/// The action sets a stored spend opened: the character holds them, and each that was not open
/// goes to the unit with its 0x019D, in the copy of the bars its prerequisites read. None
/// that is new: nothing.
fn action_sets_opened(
  state state: State,
  rules rules: Rules,
  sets sets: List(Int),
) -> #(State, List(Out)) {
  let class_bar = rules.loadout.abilities
  case limited_action_set.with_opened(saved: state.action_sets, sets:) {
    #(_, []) -> #(state, [])
    #(saved, new) -> {
      let #(state, out, _) =
        copy_sent(
          state: State(..state, action_sets: saved),
          change: BarsChanged(bars: limited_action_set.held_bars(
            saved:,
            class_bar:,
          )),
          before: limited_action_set.opened_frames(
            saved:,
            sets: new,
            class_bar:,
          ),
        )
      #(state, [out])
    }
  }
}

/// The set with the recipes a saved spend taught, the log lines of any the table has no row for
/// (the unit judged them, so one is a fault of the tables), and one 0x085F for each recipe the
/// set lacked before the answer, in order: a recipe the set holds is told nothing
/// (`schematic_book`). Each recipe told is owed to the achievements whose slots name it
/// (`achievements_owed_by`), so the end of the input ticks them in one ask.
fn recipes_taught(
  state state: State,
  rules rules: Rules,
  teaches teaches: List(Int),
  because because: String,
) -> #(State, List(Out), List(Frame)) {
  let taught =
    schematic_book.taught(
      known: state.schematics,
      tables: rules.tables,
      recipes: teaches,
      places: places_of(state:),
    )
  let logs = case taught.dropped {
    [] -> []
    dropped -> [
      Log(
        level: LogWarning,
        text: because
          <> " taught recipes: "
          <> schematic_book.dropped_text(dropped:),
      ),
    ]
  }
  #(
    achievements_owed_by(
      state: State(..state, schematics: taught.known),
      rules:,
      subjects: list.map(taught.told, fn(message) {
        achievement_earn.Schematic(
          tradeskill_schematic2_id: message.tradeskill_schematic2_id,
        )
      }),
    ),
    logs,
    list.map(taught.told, fn(message) { schematic_book.frame(message:) }),
  )
}

/// The mounts a saved item use gave: the character holds them from here on, and the client is
/// told each as a held ability and its tiers, then the chat line of each, so that the Mount key
/// finds it in the book.
fn mounts_gained(
  state state: State,
  rules rules: Rules,
  spell4_ids spell4_ids: List(Int),
  because because: String,
) -> #(State, List(Out), List(Frame)) {
  case
    ability_book.collected_added(
      tables: rules.tables,
      held: state.collected,
      spell4_ids:,
    )
  {
    Error(spell4_id) -> #(
      state,
      [
        Breaks(
          text: because
          <> " gave the spell "
          <> int.to_string(spell4_id)
          <> ", which has no Spell4 row",
        ),
      ],
      [],
    )
    Ok(gained) -> #(
      State(..state, collected: list.append(state.collected, gained)),
      [],
      list.append(
        ability_book_frame.collected(
          character_number: store.character_id_number(state.loaded.character_id),
          collected: gained,
        ),
        list.map(gained, fn(mount) {
          ability_book_frame.mount_unlocked(spell4_id: mount.spell4_id)
        }),
      ),
    )
  }
}

/// What a move, a buy or a sale left of the held items, in the order the client reads it: the
/// log lines, the unit is given the items with the answer's frames to write first, what the
/// items now held open for the objectives, the gear the worn items give, and the timer. The
/// client's intent that asked is settled when the unit applied each copy.
fn items_left(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  left left: ItemsLeft,
) -> #(State, List(Out)) {
  let held_before = state.items
  let state =
    State(
      ..state,
      items: left.items,
      currencies: left.currencies,
      buyback: left.buyback,
      spend_answered: option.unwrap(left.spend_answered, state.spend_answered),
    )
  let changed = left.items != held_before
  let #(state, copied, copy_waits) = case
    changed || left.spend_answered != None
  {
    True -> items_copied(state:, items: left.items, before: left.frames)
    False -> #(state, [], [])
  }
  // A copy writes the frames of the answer; an answer that changed no item writes them itself.
  let unwritten = case changed {
    True -> []
    False -> left.frames
  }
  let #(state, told) = settled_by(state:, rules:, now:, facts:)
  let #(state, written) = writing(state:, frames: told.frames)
  let #(state, tail, quest_waits) =
    tail_outs(state:, told: Told(..told, frames: []))
  let #(state, geared, gear_waits) = gear_copied(state:, rules:)
  let timer = left.timer(state.items)
  let #(state, own) = case seq {
    Some(seq) -> {
      let #(counted, release) =
        barrier.intent_decided(
          barrier: state.barrier,
          seq:,
          waits: list.flatten([copy_waits, quest_waits, gear_waits]),
          frames: unwritten,
        )
      #(State(..state, barrier: counted), released(release:))
    }
    None -> writing(state:, frames: unwritten)
  }
  #(state, list.flatten([left.logs, copied, written, tail, geared, timer, own]))
}

/// What a store's answer left of the held items: their log lines and frames, the items, the
/// currencies and the buyback list, and the moves of the item expiry timer for the items it
/// leaves. `spend_answered` is the `ref` of the spend this answers: the unit is given a copy
/// naming it even when no item changed.
type ItemsLeft {
  ItemsLeft(
    logs: List(Out),
    frames: List(Frame),
    items: List(HeldItem),
    currencies: currency.Currencies,
    buyback: Buyback,
    spend_answered: Option(Int),
    timer: fn(List(HeldItem)) -> List(Out),
  )
}

/// The store answered a move, a merge, a split or a delete. An item that ran out is deleted by
/// the timer's own ask: the timer goes on to the next moment, or tries again later when the
/// store refused the delete (`inventory.answered` says what each answer leaves).
fn move_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  moving moving: inventory.Moving,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let #(items, effects) =
    inventory.answered(
      tables: rules.tables,
      items: state.items,
      moving:,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  let #(logs, frames) = inventory_effects(effects:)
  let timer = case moving.change {
    inventory.Deleted(by: inventory.RemovedByExpiry, ..) ->
      case answer {
        store.ItemsSaved | store.ItemsNotSaved -> fn(held) {
          items_restarted(items: held, now:)
        }
        store.SaveRefused(..)
        | store.ItemMade(..)
        | store.StacksMade(..)
        | store.Bought(..)
        | store.Sold(..)
        | store.TurnedIn(..)
        | store.DailyLoginClaimed(..)
        | store.RewardTrackClaimed(..)
        | store.RewardTrackAlreadyClaimed(..)
        | store.DailyLoginAlreadyClaimed(..)
        | store.CurrencySet(..) -> fn(_) { items_asked_later() }
      }
    inventory.Moved(..)
    | inventory.Merged(..)
    | inventory.Split(..)
    | inventory.Deleted(by: inventory.RemovedByPlayer, ..) -> fn(held) {
      items_timer(before: held_before, after: held, now:)
    }
  }
  items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq:,
    left: ItemsLeft(
      logs:,
      frames:,
      items:,
      currencies: state.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer:,
    ),
  )
}

/// The store answered a move of crafting material: the items and the satchel's counts it left
/// are held, and the client is told.
fn satchel_move_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  moving moving: satchel_move.Moving,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let #(items, materials, effects) =
    satchel_move.answered(
      tables: rules.tables,
      items: state.items,
      materials: state.materials,
      moving:,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  let #(logs, frames) = inventory_effects(effects:)
  items_left(
    state: State(..state, materials:),
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs:,
      frames:,
      items:,
      currencies: state.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(held) { items_timer(before: held_before, after: held, now:) },
    ),
  )
}

/// The store answered a buy, a buy back or the items a command gave.
fn buy_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  purchase purchase: vendor_purchase.Purchase,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let vendor_purchase.Answered(
    items:,
    currencies:,
    buyback:,
    satchel:,
    took:,
    effects:,
  ) =
    vendor_purchase.answered(
      tables: rules.tables,
      purchase:,
      items: state.items,
      currencies: state.currencies,
      buyback: state.buyback,
      materials: state.materials,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  let #(logs, frames) = trade_effects(effects:)
  // A purchase the store saved holds the counts it changed in the supply satchel.
  let state = State(..state, materials: satchel)
  // A take the store saved takes the drop out of the holder and tells the looter after the item.
  let #(state, taken, moves) = case took {
    Ok(loot_id) ->
      loot_left_holder(
        state:,
        now:,
        loot_id:,
        looter_unit_id: facts.own_unit_id,
      )
    Error(Nil) -> #(state, [], [])
  }
  items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq:,
    left: ItemsLeft(
      logs:,
      frames: list.append(frames, taken),
      items:,
      currencies:,
      buyback:,
      spend_answered: None,
      timer: fn(held) {
        list.append(items_timer(before: held_before, after: held, now:), moves)
      },
    ),
  )
}

/// The store answered a sale.
fn sale_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  sale sale: vendor_sale.Sale,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let #(items, currencies, buyback, effects) =
    vendor_sale.answered(
      tables: rules.tables,
      sale:,
      items: state.items,
      currencies: state.currencies,
      buyback: state.buyback,
      answer:,
    )
  let #(logs, frames) = trade_effects(effects:)
  items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs:,
      frames:,
      items:,
      currencies:,
      buyback:,
      spend_answered: None,
      timer: fn(held) { items_timer(before: held_before, after: held, now:) },
    ),
  )
}

/// The store answered a repair.
fn repair_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  repair repair: vendor_repair.Repair,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  let #(items, currencies, effects) =
    vendor_repair.answered(
      tables: rules.tables,
      repair:,
      items: state.items,
      currencies: state.currencies,
      answer:,
    )
  let #(logs, frames) = trade_effects(effects:)
  items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs:,
      frames:,
      items:,
      currencies:,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(held) { items_timer(before: held_before, after: held, now:) },
    ),
  )
}

/// 0x085B: the runes put into the slots of an item. A request the rule accepts is saved by
/// the store before anything is told; any other is answered at once with its 0x085D and
/// changes nothing. An item offered in the open trade is refused as busy.
fn rune_fill_requested(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  message message: RuneInstallRequest,
) -> #(State, List(Out)) {
  use <- unless_offered(state:, guids: [message.item_guid], refused: fn(guid) {
    intent_refused(state:, seq:, frame: busy_frame(guid))
  })
  rune_change_judged(
    state:,
    rules:,
    facts:,
    seq:,
    judged: rune_install.plan(
      tables: rules.tables,
      items: state.items,
      offered: trade.offered(trade: state.trade, items: state.items),
      wearer: wearer_of(state:, rules:, place: facts.place),
      guid: message.item_guid,
      ids: message.rune_item_ids,
    ),
  )
}

/// 0x0859, 0x085A and 0x085C: a slot added to an item, emptied or rerolled. A request that
/// rolls an element draws it first; then it goes as a fill does (`rune_fill_requested`).
fn rune_slot_asked(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  asked asked: rune_edit.Asked,
) -> #(State, List(Out)) {
  draws_or(
    state:,
    count: rune_edit.entropy_needed(asked:),
    waiting: character.WaitingRuneSlot(asked:, facts:, seq:),
    otherwise: rune_slot_drawn(
      state: _,
      rules:,
      asked:,
      facts:,
      seq:,
      entropy: <<>>,
    ),
  )
}

fn rune_slot_drawn(
  state state: State,
  rules rules: Rules,
  asked asked: rune_edit.Asked,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  use <- unless_offered(state:, guids: [asked.item_guid], refused: fn(guid) {
    intent_refused(state:, seq:, frame: busy_frame(guid))
  })
  rune_change_judged(
    state:,
    rules:,
    facts:,
    seq:,
    judged: rune_edit.plan(
      tables: rules.tables,
      items: state.items,
      currencies: state.currencies,
      asked:,
      entropy:,
    ),
  )
}

/// A judged rune request: an accepted change is asked of the store, and a refusal answered.
fn rune_change_judged(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  judged judged: Result(rune_install.Change, rune_install.Refusal),
) -> #(State, List(Out)) {
  case judged {
    Ok(change) ->
      asks_store(
        state:,
        request: rune_install.request(
          change:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.ChangingRunes(change:, facts:, seq:),
      )
    Error(refusal) ->
      case rune_install.reply(refusal:) {
        rune_install.Told(frame:) -> intent_refused(state:, seq:, frame:)
        rune_install.Broke(text:) -> #(state, [Breaks(text:)])
      }
  }
}

/// The store answered a rune request's change: what the answer leaves is held and told
/// (`rune_install.answered`). An answer no rune change settles on ends the connection, the
/// state kept.
fn runes_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  change change: rune_install.Change,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let held_before = state.items
  case
    rune_install.answered(
      tables: rules.tables,
      change:,
      items: state.items,
      currencies: state.currencies,
      answer:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  {
    Error(Nil) ->
      items_answer_ends(
        state:,
        named: rune_install.named(change:),
        answer:,
        held: "the item, the runes and the credits",
        asked: "a rune change",
      )
    Ok(rune_install.Answered(items:, currencies:, effects:)) -> {
      let #(logs, frames) = inventory_effects(effects:)
      items_left(
        state:,
        rules:,
        now:,
        facts:,
        seq: Some(seq),
        left: ItemsLeft(
          logs:,
          frames:,
          items:,
          currencies:,
          buyback: state.buyback,
          spend_answered: None,
          timer: fn(held) {
            items_timer(before: held_before, after: held, now:)
          },
        ),
      )
    }
  }
}

/// The store answered a conversion's save. A save it did not make changes nothing: the client
/// is told DbFailure of the stack taken, when an item was, and the log says why.
fn conversion_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  converting converting: conversion.Converting,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let not_saved = fn(why) {
    answered_intent(
      state:,
      seq:,
      logged: [
        Log(
          level: LogWarning,
          text: "the conversion was not saved, so nothing changes: " <> why,
        ),
      ],
      frames: case conversion.source_guid(converting:) {
        Some(guid) -> [inventory.failed(guid:, code: inventory.db_failure)]
        None -> []
      },
    )
  }
  case answer {
    store.StacksMade(made:) ->
      conversion_saved(state:, rules:, now:, converting:, facts:, seq:, made:)
    store.ItemsNotSaved ->
      not_saved(
        "a later login holds the character, or what it takes and gives is not as held",
      )
    store.SaveRefused(constraint:) ->
      not_saved("the store refused it by the constraint " <> constraint)
    store.ItemMade(..)
    | store.ItemsSaved
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      items_answer_ends(
        state:,
        named: "the conversion",
        answer:,
        held: "what it takes and gives",
        asked: "a conversion",
      )
  }
}

/// The saved conversion: every holding changes together and the client is told.
fn conversion_saved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  converting converting: conversion.Converting,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let held_before = state.items
  let after =
    conversion.applied(
      holdings: conversion_holdings(state:),
      converting:,
      made:,
    )
  let state =
    achievements_owed_by(
      state: State(
        ..state,
        materials: after.materials,
        account_currencies: after.account_currencies,
        standings: after.standings,
      ),
      rules:,
      subjects: standings_reached(converting.gains),
    )
  items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs: [],
      frames: conversion.frames(
        converting:,
        made:,
        tables: rules.tables,
        now_unix_ms: step.unix_milliseconds(now:),
      ),
      items: after.items,
      currencies: after.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(held) { items_timer(before: held_before, after: held, now:) },
    ),
  )
}

/// The store answered the currency total a development command set, a character's or an
/// account's: the total the answer holds, the client's frames and one system line; or the
/// failure logged and one system line with nothing changed. Any other answer is none a
/// currency set asked for.
fn grant_answered(
  state state: State,
  rules rules: Rules,
  grant grant: dev_command.Grant,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let named = dev_command.named(grant:)
  let whose = case grant {
    dev_command.Grant(..) -> "the character's total"
    dev_command.AccountGrant(..) -> "the account's total"
  }
  let not_set = fn(level, because) {
    let #(state, written) =
      writing(state:, frames: [
        chat.system_line_frame(text: named <> " was not set"),
      ])
    #(state, [
      Log(level:, text: "dev command " <> named <> " was not set: " <> because),
      ..written
    ])
  }
  case answer {
    store.CurrencySet(amount:) ->
      case grant {
        dev_command.Grant(currency_type_id:, held:) ->
          currency_set_answered(
            state:,
            rules:,
            named:,
            currency_type_id:,
            held:,
            amount:,
          )
        dev_command.AccountGrant(account_currency_type_id:, ..) ->
          account_currency_set_answered(
            state:,
            account_currency_type_id:,
            total: amount,
          )
      }
    store.ItemsNotSaved ->
      not_set(
        LogWarning,
        whose
          <> " is not the one the connection held, or another login holds the character; nothing changed",
      )
    store.SaveRefused(constraint:) ->
      not_set(
        LogError,
        "the store refused the change by the constraint "
          <> constraint
          <> "; nothing changed",
      )
    store.ItemsSaved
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
        text: "dev command "
          <> named
          <> ": the answer is none a currency set asked for",
      ),
    ])
  }
}

/// The account currency `account_currency_type_id` the store set to `total`: the snapshot
/// holds it, the client is sent the 0x0967 and one system line. The 0x0967 alone moves the
/// client's total, so no 0xDD goes with it.
fn account_currency_set_answered(
  state state: State,
  account_currency_type_id account_currency_type_id: Int,
  total total: Int,
) -> #(State, List(Out)) {
  let state =
    State(
      ..state,
      account_currencies: account_currency.saved_total(
        account_currencies: state.account_currencies,
        account_currency_type_id:,
        amount: total,
      ),
    )
  writing(state:, frames: [
    account_currency.total_frame(account_currency_type_id:, total:),
    chat.system_line_frame(
      text: "account currency "
      <> int.to_string(account_currency_type_id)
      <> " is now "
      <> int.to_string(total),
    ),
  ])
}

/// The character currency `currency_type_id` the store set to `amount`: the total held, the
/// client's frames and one system line.
fn currency_set_answered(
  state state: State,
  rules rules: Rules,
  named named: String,
  currency_type_id currency_type_id: Int,
  held held: Int,
  amount amount: Int,
) -> #(State, List(Out)) {
  let state =
    State(
      ..state,
      currencies: currency.with_amount(
        currencies: state.currencies,
        currency_type_id:,
        total: amount,
      ),
    )
  case
    currency_type.get(
      tables: rules.tables,
      id: CurrencyTypeId(currency_type_id),
    )
  {
    // The command's check requires the type's CurrencyType row.
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "dev command "
          <> named
          <> ": the CurrencyType row of the type is missing",
      ),
    ])
    Ok(row) ->
      writing(
        state:,
        frames: list.append(
          currency.total_frames(currency_type_id:, before: held, total: amount),
          [
            chat.system_line_frame(
              text: string.lowercase(row.description)
              <> " "
              <> int.to_string(amount),
            ),
          ],
        ),
      )
  }
}

// ---- the timers ----

fn timer_fired(
  state state: State,
  rules rules: Rules,
  now now: Now,
  timer timer: character_message.Timer,
) -> #(State, List(Out)) {
  case timer {
    character_message.MailTimer -> mail_waiting(state:, rules:)
    character_message.MarketTimer -> market_due(state:, rules:)
    character_message.AuctionTimer -> auction_due(state:, rules:)
    character_message.SaveTimer -> {
      let #(state, outs) = pull(state:, rules:, now:, then: after_save.Playing)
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
            writing(state:, frames: [
              frame,
              good_contract.frame(good:),
              ..rotation
            ])
          let #(state, tail, _) = tail_outs(state:, told: quiet)
          #(
            state,
            list.flatten([written, [StartsQuestResetTimer(after_ms:)], tail]),
          )
        }
      }
    character_message.DailyLoginTimer -> daily_login_due(state:, rules:, now:)
    character_message.InviteTimer(invite:) -> {
      let #(invites, effects) =
        friend_invite.due(invites: state.invites, invite:)
      invite_decided(state:, invites:, effects:)
    }
    character_message.NeighbourInviteTimer -> {
      let #(neighbouring, effects) =
        neighbour_invite.due(
          state: state.neighbouring,
          own: neighbour_sender(state:),
        )
      neighbour_decided(state: State(..state, neighbouring:), effects:)
    }
    // A round of a connection that is ending reads nothing and starts no other.
    character_message.AccountRoundTimer ->
      case rules.ending_by_ms {
        Some(_) -> #(state, [])
        None ->
          account_status_decided(
            state:,
            decided: account_status.fired(state: state.account_status),
          )
      }
    character_message.FriendRoundTimer ->
      case rules.ending_by_ms {
        Some(_) -> #(state, [])
        None ->
          friends_decided(
            state:,
            decided: friend_status.fired(
              state: state.friends,
              held: state.friendships,
              neighbours: state.neighbouring.neighbours,
            ),
          )
      }
    character_message.WhoResendTimer ->
      who_decided(state:, decided: who_list.resend(state: state.who))
    character_message.ChallengeTimer ->
      challenge_stepped(
        state:,
        now:,
        before: None,
        step: challenge.timer_due(
          tables: rules.tables,
          book: state.challenges,
          owner: track_owner(state:),
          now_ms: now.monotonic_ms,
        ),
      )
    character_message.RemovalTimer(number:) ->
      group_decided(
        state:,
        decided: group.removal_due(group: state.group, number:),
      )
    character_message.GroupRetryTimer ->
      group_decided(
        state:,
        decided: group.retry_due(
          group: state.group,
          connection: rules.connection,
          card: fn(own_realm) { group_player(state:, rules:, own_realm:).card },
        ),
      )
    character_message.ChannelRetryTimer ->
      channels_decided(
        state:,
        decided: custom_channels.retry_due(
          state: state.channels,
          player: channel_player(state:, rules:),
        ),
      )
    character_message.GuildRetryTimer ->
      guild_decided(
        state:,
        decided: guild.retry_due(
          state: state.guild,
          player: guild_player(state:, rules:),
        ),
      )
    character_message.GuildInviteTimer(invite:) ->
      guild_decided(
        state:,
        decided: guild.invite_due(state: state.guild, number: invite),
      )
    character_message.LootHolderTimer -> {
      let loot_holder.Held(holder:, frames:, moves:) =
        loot_holder.due(holder: state.loot_holder, now_ms: now.monotonic_ms)
      let #(state, written) =
        writing(state: State(..state, loot_holder: holder), frames:)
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
      let #(state, written) = writing(state:, frames:)
      let #(state, tail, _) =
        tail_outs(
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
        [_, ..] -> pull(state:, rules:, now:, then: after_save.Playing)
      }
      #(state, list.flatten([written, tail, saved]))
    }
  }
}

// ---- the save: one pull of the unit's place and health, one statement ----

/// The unit is asked for its place and health, numbered by the character's own count of pulls
/// and not by the save's number. A periodic save sends none while a pull is out; a camp's, a
/// leave's or a stop's supersedes the one out: its deadline is cancelled, its late report is
/// dropped by its number, and the save is made with the new pull's own report. A unit that has
/// sent its last message answers nothing, so the pull is answered by the report that message
/// carried, saved as `final` saves an end's.
fn pull(
  state state: State,
  rules rules: Rules,
  now now: Now,
  then then: after_save.AfterSave,
) -> #(State, List(Out)) {
  // Nothing saves the place while an end's save is held: a new save takes a higher number and
  // supersedes the request the end's notice waits for.
  use <- bool.guard(when: end_save_held(state:), return: #(state, []))
  // Nor is a periodic save made while the player is held for a camp's save.
  use <- bool.guard(
    when: then == after_save.Playing && character.camp_held(state.retry),
    return: #(state, []),
  )
  use <- bool.lazy_guard(when: state.unit_ended, return: fn() {
    final(
      state:,
      rules:,
      now:,
      from: state.unit,
      report: state.report,
      then:,
      warning: None,
    )
  })
  case then, state.pulling {
    after_save.Rejoining(..), _ ->
      panic as "a recovery is made by the unit's last message, never asked of the unit"
    after_save.Playing, Some(_) -> #(state, [])
    // A second end while the first end's pull is out asks the unit nothing more.
    after_save.Leaving(..),
      Some(character.Pulling(then: after_save.Leaving(..), ..))
    -> #(state, [])
    after_save.Playing, None
    | after_save.Camped, _
    | after_save.Leaving(..), _
    -> {
      let request = state.pull_counter + 1
      // A new save supersedes a periodic save that waits to be asked again.
      let cancelled_wait = case state.retry {
        Some(_) -> [CancelsSaveRetry]
        None -> []
      }
      let state = State(..state, retry: None)
      // A camp gives up the stay before it saves, as main's `LeavesWorld` did: the report is the
      // unit's after its casts ended, and a stop or a lost save still leaves the creatures told.
      let #(state, before) = case then {
        after_save.Camped -> {
          let #(state, behind) = left_behind(state:, unit_told: True)
          let #(invites, effects) = friend_invite.left(invites: state.invites)
          let #(state, invited) = invite_decided(state:, invites:, effects:)
          let #(state, uninvited) = neighbour_invite_left(state)
          let #(state, ungrouped) =
            group_decided(
              state:,
              decided: group.left(
                group: state.group,
                connection: rules.connection,
              ),
            )
          let #(state, unguilded) =
            guild_decided(
              state:,
              decided: guild.left(
                state: state.guild,
                connection: rules.connection,
                character_id: state.character_id,
              ),
            )
          let #(state, unchannelled) =
            channels_decided(
              state:,
              decided: custom_channels.left(
                state: state.channels,
                player: channel_player(state:, rules:),
              ),
            )
          #(
            state,
            list.flatten([
              behind,
              invited,
              uninvited,
              ungrouped,
              unguilded,
              unchannelled,
            ]),
          )
        }
        // A logout ends the connection, and the drops in the holder end with it.
        after_save.Leaving(..) -> #(
          State(
            ..state,
            loot_holder: loot_holder.cleared(holder: state.loot_holder),
          ),
          [],
        )
        after_save.Playing | after_save.Rejoining(..) -> #(state, [])
      }
      let superseded = case state.pulling {
        Some(character.Pulling(request: out, ..)) -> [
          CancelsReportDeadline(request: out),
        ]
        None -> []
      }
      #(
        State(
          ..state,
          pull_counter: request,
          pulling: Some(character.Pulling(request:, then:)),
        ),
        list.flatten([
          cancelled_wait,
          superseded,
          before,
          [
            // The deadline starts before the question: an answer taken at once cancels it.
            StartsReportDeadline(request:),
            ToUnit(unit_message.ReportNow(from: state.address, request:)),
          ],
        ]),
      )
    }
  }
}

/// Whether a last message of `from` is the attached unit's first: a second one, or one of a unit
/// the character is not attached to, is dropped.
fn unit_end_wanted(
  state state: State,
  from from: unit_address.UnitAddress,
) -> Bool {
  from == state.unit && !state.unit_ended
}

/// The unit's map crashed while the world stands, and the unit's last message `MapLost` is taken
/// (its report held). The unit has ended, so it is told nothing, and what the character was doing
/// goes on from there:
/// - a leave already started is the old unit's end, and goes on to where it was going;
/// - a camp's or a logout's pull that is out is answered by the report, and its continuation is
///   kept;
/// - any other stay gives up its timers, chat groups and drops as a map change does, saves the
///   report's place, and then asks the host to join the same place again (`Rejoining`).
fn map_lost(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  report report: unit_report.Report,
  pulling pulling: Option(character.Pulling),
) -> #(State, List(Out)) {
  case state.leaving, pulling {
    Some(leaving), _ if leaving.unit == from ->
      leave_progressed(
        state:,
        rules:,
        leaving: character.Leaving(..leaving, ended: True),
      )
    _, Some(character.Pulling(then: after_save.Camped as then, ..))
    | _, Some(character.Pulling(then: after_save.Leaving(..) as then, ..))
    ->
      final(
        state:,
        rules:,
        now:,
        from:,
        report: state.report,
        then:,
        warning: None,
      )
    _, Some(character.Pulling(then: after_save.Playing, ..))
    | _, Some(character.Pulling(then: after_save.Rejoining(..), ..))
    | _, None
    -> {
      // An end's or a camp's save is held: it is the one the end or the leave waits for, so the
      // map's loss leaves the stay's timers and the save as they are.
      use <- bool.guard(
        when: save_held(state:),
        return: #(state, [
          Log(
            level: LogWarning,
            text: "the unit's map was lost: " <> held_save_line,
          ),
        ]),
      )
      let #(state, behind) = left_behind(state:, unit_told: False)
      let held = option.unwrap(state.report, report)
      let #(state, saved) =
        saved_or_skipped(
          state:,
          rules:,
          now:,
          report: Some(held),
          then: after_save.Rejoining(place: held.place, health: held.health),
          warning: "the unit's map was lost",
        )
      #(state, list.append(behind, saved))
    }
  }
}

/// The unit's last message is taken with its `report`: an outstanding pull is answered by it (its
/// deadline cancelled), and a report above the newest held is the one held. `then` decides what
/// the end does with the state that leaves.
fn last_report_taken(
  state state: State,
  report report: Option(unit_report.Report),
  then then: fn(State) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  let cancelled = case state.pulling {
    Some(character.Pulling(request:, ..)) -> [
      CancelsReportDeadline(request:),
    ]
    None -> []
  }
  let held = case report {
    Some(report) ->
      case newer(state:, report:) {
        True -> Some(report)
        False -> state.report
      }
    None -> state.report
  }
  let #(state, outs) = then(State(..state, report: held, pulling: None))
  #(state, list.append(cancelled, outs))
}

/// A trigger of the character's own that reads the unit's facts fired: the unit is asked for
/// them, and the trigger is taken as the input it was when the answer comes. A
/// trigger that fires again while its probe is out sends none.
fn fired(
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
      emoted_at(state: answered, rules:, facts:, emote_id:, target_unit_id:),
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
      unwanted(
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

/// The unit's answer to the pull: taken only from the attached unit, for the request waited for
/// and above the newest report held; any other is dropped with a debug line.
fn reported(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  request request: Int,
  report report: unit_report.Report,
) -> #(State, List(Out)) {
  case from == state.unit, state.pulling {
    False, _ -> dropped(state:, what: "a report")
    True, None ->
      unwanted(state:, text: "a report was dropped: none was asked for")
    True, Some(character.Pulling(request: waited, then:)) ->
      case waited == request, newer(state:, report:) {
        False, _ ->
          unwanted(
            state:,
            text: "a report was dropped: it answers request "
              <> int.to_string(request)
              <> " and the character waits for "
              <> int.to_string(waited),
          )
        True, False ->
          unwanted(
            state:,
            text: "a report was dropped: it is not above the newest the character holds",
          )
        True, True ->
          report_taken(state:, rules:, now:, request:, report:, then:)
      }
  }
}

/// The report the pull waited for is the newest: it is saved, unless the store already holds
/// this very save (the report is then taken, the pull ends and the number the save would have
/// had stays unused).
fn report_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: Int,
  report report: unit_report.Report,
  then then: after_save.AfterSave,
) -> #(State, List(Out)) {
  let before = [CancelsReportDeadline(request:)]
  use <- bool.guard(when: end_save_held(state:), return: #(state, before))
  let #(saves, save) = report_save(state:, rules:, now:, report:)
  let repeated = case then {
    after_save.Playing ->
      character.repeats_acknowledged(saves: state.saves, request: save)
    after_save.Camped | after_save.Leaving(..) | after_save.Rejoining(..) ->
      False
  }
  case repeated {
    True -> {
      let #(state, outs) =
        after_save(
          state: State(..state, report: Some(report), pulling: None),
          then:,
          lines: [],
        )
      #(state, list.append(before, outs))
    }
    False -> ask_report_save(state:, saves:, save:, report:, then:, before:)
  }
}

/// Whether the report is above the newest the character took.
fn newer(state state: State, report report: unit_report.Report) -> Bool {
  case state.report {
    Some(held) -> report.revision > held.revision
    None -> True
  }
}

fn unwanted(state state: State, text text: String) -> #(State, List(Out)) {
  #(state, [Log(level: LogDebug, text:)])
}

/// The pull's deadline passed: the report is saved that the character holds, with a warning, or
/// none is saved when it holds none (the place the last save wrote stands). The deadline of any
/// other request is dropped.
fn report_late(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: Int,
) -> #(State, List(Out)) {
  case state.pulling {
    Some(character.Pulling(request: waited, then:)) if waited == request ->
      saved_or_skipped(
        state:,
        rules:,
        now:,
        report: state.report,
        then:,
        warning: "the unit's report was late",
      )
    Some(_) | None ->
      unwanted(
        state:,
        text: "a report's deadline was dropped: the character waits for no such request",
      )
  }
}

/// The unit camped, its map ended, or it ended: its final report, or the last held when it gave
/// none, is saved, then `then`. Only the attached unit's end counts.
fn final(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  report report: Option(unit_report.Report),
  then then: after_save.AfterSave,
  warning warning: Option(String),
) -> #(State, List(Out)) {
  case from == state.unit {
    False -> dropped(state:, what: "an end")
    True ->
      case warning {
        None ->
          case report {
            Some(report) ->
              save_report(state:, rules:, now:, report:, then:, before: [])
            None ->
              saved_or_skipped(
                state:,
                rules:,
                now:,
                report:,
                then:,
                warning: "",
              )
          }
        Some(warning) ->
          saved_or_skipped(state:, rules:, now:, report:, then:, warning:)
      }
  }
}

/// Saves `report` when there is one, with `warning` first; with none, nothing is saved, the
/// warning says so, and `then` goes on.
fn saved_or_skipped(
  state state: State,
  rules rules: Rules,
  now now: Now,
  report report: Option(unit_report.Report),
  then then: after_save.AfterSave,
  warning warning: String,
) -> #(State, List(Out)) {
  let state = State(..state, pulling: None)
  case report {
    Some(report) ->
      save_report(state:, rules:, now:, report:, then:, before: [
        Log(level: LogWarning, text: case end_save_held(state:) {
          True -> warning <> ": " <> held_save_line
          False -> warning <> ": the last report held is saved"
        }),
      ])
    None ->
      after_save(state:, then:, lines: [
        Log(
          level: LogWarning,
          text: warning
            <> ": the unit gave no report, so the place was not saved and the last save stands",
        ),
      ])
  }
}

/// The save retry timer fired: when `state.retry` still holds the request, and an end has time
/// left, the same request is asked again (`Ask` with the same epoch and save sequence), with
/// the wear the items have now; an end with no time left gives up (`save_retry.decide`); a
/// firing after the retry was cancelled or superseded asks nothing.
fn retry_due(
  state state: State,
  rules rules: Rules,
  now now: Now,
) -> #(State, List(Out)) {
  case state.retry, state.asking {
    Some(character.Retry(request:, then:, tries:, saved:)), None ->
      case then, time_left_ms(rules:, now:) <= 0 {
        after_save.Leaving(..), True ->
          after_save(state: State(..state, retry: None), then:, lines: [
            Log(
              level: LogWarning,
              text: character_ask.unsaved_line(
                saved:,
                reason: "no time was left to ask again",
              ),
            ),
          ])
        after_save.Leaving(..), False
        | after_save.Playing, _
        | after_save.Camped, _
        | after_save.Rejoining(..), _
        -> {
          let kind = character_ask.SavingPlace(then:)
          // The wear is the one the items have now: with the losses of its first asking the save
          // would undo a repair paid for in the wait, or lose a death met in it.
          let request =
            store.SavePlace(
              ..request,
              wear: wear.to_save(tables: rules.tables, items: state.items),
            )
          #(
            State(
              ..state,
              saves: character.asking_save(saves: state.saves, request:),
              retry: Some(character.Retry(
                request:,
                then:,
                tries: tries + 1,
                saved:,
              )),
              asking: Some(kind),
            ),
            [Ask(request: store.Move(request:), kind:)],
          )
        }
      }
    // A firing after its wait was cancelled asks nothing.
    None, _ -> dropped(state:, what: "a save retry")
    // A firing while another ask is out asks nothing. An end's request is kept and its wait
    // starts again, for the end's notice waits for that save, as is a camp's, which the player
    // is held for; a periodic save's request is dropped: the next save tick saves the place
    // afresh.
    Some(_), Some(_) ->
      case save_held(state:) {
        True -> #(state, [
          CancelsSaveRetry,
          StartsSaveRetry(after_ms: save_retry.retry_wait_ms),
        ])
        False ->
          dropped(state: State(..state, retry: None), what: "a save retry")
      }
  }
}

/// One statement saves the report's place and health with the character's own columns, the
/// ask is held, and the report is the newest the character holds.
fn save_report(
  state state: State,
  rules rules: Rules,
  now now: Now,
  report report: unit_report.Report,
  then then: after_save.AfterSave,
  before before: List(Out),
) -> #(State, List(Out)) {
  // The place is not saved again while an end's save is held: the held request is the one the
  // end's notice waits for.
  use <- bool.guard(when: end_save_held(state:), return: #(state, before))
  let #(saves, save) = report_save(state:, rules:, now:, report:)
  ask_report_save(state:, saves:, save:, report:, then:, before:)
}

/// The ask of `save`, the report's save made with `saves`.
fn ask_report_save(
  state state: State,
  saves saves: character.Saves,
  save save: store.MoveRequest,
  report report: unit_report.Report,
  then then: after_save.AfterSave,
  before before: List(Out),
) -> #(State, List(Out)) {
  let kind = character_ask.SavingPlace(then:)
  let cancelled_wait = case state.retry {
    Some(_) -> [CancelsSaveRetry]
    None -> []
  }
  #(
    State(
      ..state,
      saves: character.asking_save(saves:, request: save),
      report: Some(report),
      pulling: None,
      asking: Some(kind),
      retry: Some(character.Retry(
        request: save,
        then:,
        tries: 1,
        saved: character_ask.NotSaved,
      )),
    ),
    list.flatten([
      cancelled_wait,
      before,
      [Ask(request: store.Move(request: save), kind:)],
    ]),
  )
}

/// The save of the report's place with what the character holds, and the saves that hold its
/// number.
fn report_save(
  state state: State,
  rules rules: Rules,
  now now: Now,
  report report: unit_report.Report,
) -> #(character.Saves, store.MoveRequest) {
  character.save(
    saves: state.saves,
    account_id: rules.account_id,
    character_id: state.character_id,
    saved_at_unix_ms: step.unix_milliseconds(now:),
    place: report.place,
    health: report.health,
    experience: state.experience,
    rest_experience: state.rest_experience,
    path_experience: state.path_experience,
    level: state.loaded.level,
    quests: quest_log.rows(log: state.quests, now_ms: now.monotonic_ms),
    action_sets: limited_action_set.rows(saved: state.action_sets),
    daily_login: state.daily_login,
    wear: wear.to_save(tables: rules.tables, items: state.items),
  )
}

/// The client's salvage request for an item (0x015E), decided by `loot_bag.decide`. A request
/// the client's sender never makes, and an item with nothing to give, are logged and answered
/// with nothing; one the client's own check refuses is answered with the item error; a bag with a
/// record, and gear, asks the host for the roll that picks what it gives; a quest item's yield
/// is fixed, so the store is asked at once.
fn loot_bag_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: ItemSalvageRequest,
) -> #(State, List(Out)) {
  let place = request.place
  use <- unless_offered(
    state:,
    guids: [request.item_guid, ..guid_at(state:, place:)],
    refused: fn(guid) { writing(state:, frames: [busy_frame(guid)]) },
  )
  case
    loot_bag.decide(
      tables: rules.tables,
      items: state.items,
      contents: rules.bag_contents,
      level: state.loaded.level,
      place:,
      item_guid: request.item_guid,
    )
  {
    loot_bag.NotSent -> #(state, [
      Log(
        level: LogWarning,
        text: "the salvage request names the place "
          <> int.to_string(place.location)
          <> "/"
          <> int.to_string(place.bag_index)
          <> " and the item "
          <> int.to_string(request.item_guid)
          <> ", which the client's sender never makes, so it is not acted on",
      ),
    ])
    loot_bag.NoEffect(why:) -> #(state, [
      Log(
        level: LogWarning,
        text: "the salvage request for the item "
          <> int.to_string(request.item_guid)
          <> " is not acted on: "
          <> why,
      ),
    ])
    loot_bag.Refused(item:, code:) ->
      event_outs(
        state:,
        told: Told(..quiet, frames: [
          inventory.failed(guid: item.item_guid, code:),
        ]),
      )
    loot_bag.Gives(bag:, yields:) ->
      bag_given(
        state:,
        rules:,
        now:,
        bag:,
        wanted: list.map(yields, fn(yield) { #(Item2Id(yield), 1) }),
        satchel: [],
      )
    loot_bag.Opens(bag:, drops:) ->
      draws_or(
        state:,
        count: creature_drop.pick_bytes,
        waiting: character.WaitingBagOpen(bag:, drops:),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

/// The host drew the roll of an opening or a salvage: the item it gives is picked among
/// `drops`. A crafting material goes to the supply satchel first, and what the satchel does not
/// take goes to the bags.
fn bag_drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  bag bag: HeldItem,
  drops drops: List(Drop),
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let yield = creature_drop.pick_among(drops:, entropy:)
  let routed =
    supply_satchel.route(
      tables: rules.tables,
      held: state.materials,
      item2_id: Item2Id(yield),
      count: 1,
    )
  bag_given(
    state:,
    rules:,
    now:,
    bag:,
    wanted: [#(Item2Id(yield), routed.returned)],
    satchel: routed.changes,
  )
}

/// The store is asked to remove the bag or the salvaged item (or lower its stack) and give
/// each item of `wanted`, with its amount for the bags, and the satchel's changes, all together.
/// The bag is taken out of the bags first, so one that was the last of its stack frees its slot
/// for what it gives; when any of it has no place the whole is refused with Item_InventoryFull,
/// the bag kept. The growth of the bag's own stack (a bag that yields itself) is in `bag_after`.
fn bag_given(
  state state: State,
  rules rules: Rules,
  now now: Now,
  bag bag: HeldItem,
  wanted wanted: List(#(Item2Id, Int)),
  satchel satchel: List(store.MaterialChange),
) -> #(State, List(Out)) {
  let lowered =
    bag_taken(items: state.items, bag:, bag_after: bag.stack_count - 1)
  case inventory.size(items: lowered, tables: rules.tables) {
    Error(refusal) -> #(state, [
      Ends(
        level: LogError,
        text: "the opening of the item "
          <> int.to_string(bag.item_guid)
          <> ", whose bags are not read: "
          <> inventory.describe(refusal:),
      ),
    ])
    Ok(size) ->
      case
        item_placement.place_all(
          tables: rules.tables,
          items: lowered,
          size:,
          wanted:,
          unix_ms: step.unix_milliseconds(now:),
        )
      {
        Error(#(_, item_placement.NoRoom)) ->
          event_outs(
            state:,
            told: Told(..quiet, frames: [
              inventory.failed(
                guid: bag.item_guid,
                code: inventory.inventory_full,
              ),
            ]),
          )
        Error(#(item2_id, item_placement.Unread(text:))) -> #(state, [
          Log(
            level: LogError,
            text: "the opening of the item "
              <> int.to_string(bag.item_guid)
              <> " gives the item "
              <> int.to_string(item2_id.value)
              <> ", which the tables do not read: "
              <> text,
          ),
        ])
        Ok(placed) -> {
          let own = fn(growth: store.StackGrowth) {
            growth.item_guid == bag.item_guid
          }
          let bag_after = case
            list.flat_map(placed, fn(one) { one.grow }) |> list.find(own)
          {
            Ok(growth) -> growth.new_count
            Error(Nil) -> bag.stack_count - 1
          }
          let placed =
            list.map(placed, fn(one) {
              store.Placed(
                ..one,
                grow: list.filter(one.grow, fn(growth) { !own(growth) }),
              )
            })
          asks_store(
            state:,
            request: store.Items(store.OpenBag(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              bag:,
              bag_after:,
              placed:,
              satchel: option.from_result(list.first(satchel)),
            )),
            kind: character_ask.OpeningBag(
              bag:,
              bag_after:,
              yields: list.map(wanted, fn(want) { { want.0 }.value }),
              placed:,
              satchel:,
            ),
          )
        }
      }
  }
}

/// The items with the bag's stack at `bag_after` (the bag gone when that is 0).
fn bag_taken(
  items items: List(HeldItem),
  bag bag: HeldItem,
  bag_after bag_after: Int,
) -> List(HeldItem) {
  case bag_after {
    0 -> inventory.without(items:, guid: bag.item_guid)
    _ ->
      list.map(items, fn(item) {
        case item.item_guid == bag.item_guid {
          True -> store.HeldItem(..item, stack_count: bag_after)
          False -> item
        }
      })
  }
}

/// The store answered the opening or salvage of `bag`. Saved: the bag is gone or lowered, the
/// satchel holds its new count, the stacks that grew hold their new counts and the made stack
/// (with the guid the store gave it) joins the bags; the client is told the removal or the
/// lowered count, then the satchel's count, then the growth, then the added item, each item
/// change with the Salvage reason. A save the store did not make keeps the bag and
/// tells DbFailure. Any other answer ends the connection, the state kept.
fn loot_bag_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  bag bag: HeldItem,
  bag_after bag_after: Int,
  yields yields: List(Int),
  placed placed: List(store.Placed),
  satchel satchel: List(store.MaterialChange),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.StacksMade(made:) ->
      bag_saved(
        state:,
        rules:,
        now:,
        bag:,
        bag_after:,
        grow: list.flat_map(placed, fn(one) { one.grow }),
        satchel:,
        made:,
      )
    store.ItemsNotSaved ->
      bag_not_saved(
        state:,
        bag:,
        yields:,
        why: "a later login holds the character, or the bags or the satchel are not as held",
      )
    store.SaveRefused(constraint:) ->
      bag_not_saved(
        state:,
        bag:,
        yields:,
        why: "the store refused it by the constraint " <> constraint,
      )
    store.ItemMade(..)
    | store.ItemsSaved
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      items_answer_ends(
        state:,
        named: "the opening of the item " <> int.to_string(bag.item_guid),
        answer:,
        held: "the bag or the bags",
        asked: "an opening of a loot bag",
      )
  }
}

/// The opening of `bag` was not saved: the bag is kept, the client is told DbFailure and the log
/// says why.
fn bag_not_saved(
  state state: State,
  bag bag: HeldItem,
  yields yields: List(Int),
  why why: String,
) -> #(State, List(Out)) {
  let #(state, told) =
    event_outs(
      state:,
      told: Told(..quiet, frames: [
        inventory.failed(guid: bag.item_guid, code: inventory.db_failure),
      ]),
    )
  #(state, [
    Log(
      level: LogWarning,
      text: "the opening of the item "
        <> int.to_string(bag.item_guid)
        <> " that gives the item "
        <> string.join(list.map(yields, int.to_string), with: " and ")
        <> " was not saved, so the bag is kept: "
        <> why,
    ),
    ..told
  ])
}

/// The saved opening or salvage of `bag`: the items and the satchel change, the client is told
/// in order and the objectives are read over what is held now.
fn bag_saved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  bag bag: HeldItem,
  bag_after bag_after: Int,
  grow grow: List(store.StackGrowth),
  satchel satchel: List(store.MaterialChange),
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let before = state.items
  let items =
    list.append(
      inventory.grown(items: bag_taken(items: before, bag:, bag_after:), grow:),
      made,
    )
  let state =
    State(
      ..state,
      items:,
      materials: supply_satchel.after(held: state.materials, changes: satchel),
    )
  let #(state, copied, _) = items_copied(state:, items:, before: [])
  let unix_ms = step.unix_milliseconds(now:)
  let reason = item_frame.salvage
  let lowered = bag.stack_count - 1
  let frames =
    list.flatten([
      [
        case lowered {
          0 -> item_frame.item_removed_frame(guid: bag.item_guid, reason:)
          _ ->
            item_frame.count_changed_frame(
              guid: bag.item_guid,
              count: lowered,
              reason:,
            )
        },
      ],
      case lowered > 0 && bag_after != lowered {
        True -> [
          item_frame.count_changed_frame(
            guid: bag.item_guid,
            count: bag_after,
            reason:,
          ),
        ]
        False -> []
      },
      character_frame.supply_satchel_frames(changes: satchel),
      item_frame.grown_then_made_frames(
        tables: rules.tables,
        grow:,
        made:,
        now_unix_ms: unix_ms,
        reason:,
      ),
    ])
  let #(state, told) = event_outs(state:, told: Told(..quiet, frames:))
  let #(state, counted) = fired(state:, trigger: character_message.HeldChange)
  #(
    state,
    list.flatten([
      copied,
      told,
      items_timer(before:, after: items, now:),
      counted,
    ]),
  )
}

/// What the character's hidden circles are read from.
fn places_of(state state: State) -> discovery.Places {
  discovery.Places(
    character_id: store.character_id_number(state.character_id),
    stored: state.hidden_centres,
  )
}

/// The craft the unit's cast raised. One of a recipe of a circuit tradeskill that is no plain
/// one is the start of a circuit craft, raised at its press; every other is a plain craft at its
/// last go, which `craft.decide` judges over what the character holds. One that makes nothing is
/// logged and the client is told 0x853 pass 0 (it keeps a craft pending until that arrives); one
/// it accepts asks the store for the materials, the item and the experience together, and the
/// frames and the state wait for the answer.
fn craft_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  station station: Int,
  schematic schematic: Int,
  count count: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let circuit =
    craft.schematic_row(tables: rules.tables, schematic_id: schematic)
    |> result.map(fn(row) {
      !craft_spell.is_plain(schematic: row)
      && craft_spell.is_of_a_circuit_tradeskill(
        tables: rules.tables,
        schematic: row,
      )
    })
    |> result.unwrap(False)
  use <- bool.lazy_guard(when: circuit, return: fn() {
    circuit_started(state:, rules:, station:, schematic:, count:, facts:)
  })
  let decided =
    craft.decide(
      window: state.window,
      station:,
      player: standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
      book: state.tradeskills,
      known: state.schematics,
      materials: state.materials,
      items: state.items,
      currencies: state.currencies,
      logged: state.logged,
      now_unix_ms: step.unix_milliseconds(now:),
      schematic_id: schematic,
      count:,
      bonuses: bonuses_of(state:, rules:),
    )
  case decided {
    Error(why) ->
      craft_refused(state:, schematic:, why: craft.refusal_text(why))
    Ok(crafted) ->
      asks_store(
        state: State(..state, logged: crafted.logged),
        request: store.Items(
          store.CraftItem(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_id: crafted.tradeskill_id,
            experience: crafted.entry.experience,
            experience_after: crafted.experience_after,
            taken: crafted.taken,
            satchel: crafted.satchel,
            placed: [crafted.placed],
          ),
        ),
        kind: character_ask.Crafting(crafted:, facts:),
      )
  }
}

/// The start of a circuit craft: a refusal is told as 0x854 with the craft held, since the
/// client is busy from its press until a 0x854 or a 0x853 comes; a start the rule accepts draws
/// the element of each socket.
fn circuit_started(
  state state: State,
  rules rules: Rules,
  station station: Int,
  schematic schematic: Int,
  count count: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case
    circuit_craft.start(
      at: grid_at(state:, rules:, station:, facts:),
      current: state.grid_craft.current,
      schematic_id: schematic,
      count:,
      book: state.tradeskills,
      known: state.schematics,
      materials: state.materials,
      items: state.items,
      bonuses: bonuses_of(state:, rules:),
    )
  {
    Error(why) ->
      grid_unfinished(
        state:,
        what: "the start of a circuit craft of " <> craft.named(schematic),
        why: circuit_craft.refusal_text(why),
      )
    Ok(starting) ->
      draws_or(
        state:,
        count: circuit_craft.draw_bytes(sockets: starting.sockets),
        waiting: character.WaitingCircuitStart(starting:, facts:),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

/// The host drew the elements: the store is asked for the materials and the craft.
fn circuit_start_drawn(
  state state: State,
  rules rules: Rules,
  starting starting: circuit_craft.Starting,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let start =
    grid_craft.Start(
      ..starting.start,
      socket_groups: circuit_craft.elements(
        sockets: starting.sockets,
        drawable: starting.drawable,
        entropy:,
      ),
    )
  craft_start_asked(state:, rules:, start:, facts:, seq: None)
}

/// The store is asked for the materials and the craft of `start`.
fn craft_start_asked(
  state state: State,
  rules rules: Rules,
  start start: grid_craft.Start,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
) -> #(State, List(Out)) {
  grid_saves(
    state:,
    save: grid_craft.SavingStart(start:, facts:, seq:),
    request: store.StartCraft(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      tradeskill_id: start.tradeskill_id,
      experience: start.experience,
      tradeskill_schematic2_id: start.schematic_id,
      craft_count: start.count,
      socket_groups: start.socket_groups,
      taken: start.taken,
      satchel_out: start.satchel,
    ),
  )
}

/// Whether the finish `press` of the craft held may be made at the station.
fn circuit_judged(
  state state: State,
  rules rules: Rules,
  now now: Now,
  held held: store.CurrentCraft,
  press press: TradeskillCircuitFinish,
  station station: Int,
  facts facts: unit_facts.Facts,
) -> Result(circuit_craft.Judged, circuit_craft.Refusal) {
  circuit_craft.judge(
    at: grid_at(state:, rules:, station:, facts:),
    craft: held,
    press:,
    book: state.tradeskills,
    materials: state.materials,
    items: state.items,
    currencies: state.currencies,
    entitlements: entitlement_counts(state, rules),
    logged: state.logged,
    now_unix_ms: step.unix_milliseconds(now:),
    crafter_character_id: store.character_id_number(state.character_id),
    bonuses: bonuses_of(state:, rules:),
  )
}

/// The finish cast of a circuit craft began: the craft held is pinned to it when the whole
/// finish may be made.
fn circuit_began(
  state state: State,
  rules rules: Rules,
  now now: Now,
  client_cast_id client_cast_id: Int,
  press press: TradeskillCircuitFinish,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let what =
    "the finish cast of the circuit craft of "
    <> craft.named(press.schematic_id)
  case
    grid_craft.began(
      state: state.grid_craft,
      client_cast_id:,
      schematic_id: press.schematic_id,
      circuit: Some(press),
    )
  {
    Ok(grid_craft.State(current: Some(held), ..) as grid) ->
      case
        circuit_judged(
          state:,
          rules:,
          now:,
          held:,
          press:,
          station: press.station_unit_id,
          facts:,
        )
      {
        Ok(_) -> #(State(..state, grid_craft: grid), [])
        Error(why) ->
          grid_unfinished(state:, what:, why: circuit_craft.refusal_text(why))
      }
    Ok(grid_craft.State(current: None, ..)) | Error(Nil) ->
      grid_unfinished(
        state:,
        what:,
        why: "the character holds no circuit craft of it",
      )
  }
}

/// The finish cast of the circuit craft `held` landed: the finish is judged again over what the
/// character holds now, and then rolled.
fn circuit_landed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  held held: store.CurrentCraft,
  press press: TradeskillCircuitFinish,
  station station: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case circuit_judged(state:, rules:, now:, held:, press:, station:, facts:) {
    Error(why) ->
      grid_unfinished(
        state:,
        what: "the finish of the circuit craft of "
          <> craft.named(held.tradeskill_schematic2_id),
        why: circuit_craft.refusal_text(why),
      )
    Ok(judged) ->
      draws_or(
        state:,
        count: random.word_bytes,
        waiting: character.WaitingCircuitRoll(judged:, held:, facts:),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

/// The host drew the roll: the store is asked once for the end of the craft, the core, the
/// credits, the item or the fail item and the experience.
fn circuit_rolled(
  state state: State,
  rules rules: Rules,
  judged judged: circuit_craft.Judged,
  held held: store.CurrentCraft,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let #(outcome, crafted) = circuit_craft.rolled(judged:, entropy:)
  let credits = currency.credits(currencies: state.currencies)
  let credits_after = credits - judged.figures.cost
  grid_saves(
    state: State(..state, logged: crafted.logged),
    save: grid_craft.SavingCircuit(
      crafted:,
      outcome:,
      credits_after:,
      craft: held,
      facts:,
    ),
    request: store.FinishCircuit(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      craft_id: held.craft_id,
      credits_held: credits,
      credits_after:,
      tradeskill_id: crafted.tradeskill_id,
      experience: crafted.entry.experience,
      experience_after: crafted.experience_after,
      taken: crafted.taken,
      satchel: crafted.satchel,
      placed: [crafted.placed],
    ),
  )
}

/// A craft that made nothing: the log says why and the client is told 0x853 pass 0.
fn craft_refused(
  state state: State,
  schematic schematic: Int,
  why why: String,
) -> #(State, List(Out)) {
  let #(state, written) =
    writing(state:, frames: craft_spell.failed_frames(schematic_id: schematic))
  #(state, [
    Log(
      level: LogWarning,
      text: "the craft of the schematic "
        <> int.to_string(schematic)
        <> " made nothing: "
        <> why,
    ),
    ..written
  ])
}

/// The store answered a craft. Saved: the materials leave the bags and the satchel, the item is
/// made (with the guid the store gave it) or its stack grows, the experience is added and the
/// recipes the new tier teaches join the set; the client is told in that order, then the
/// result. A save the store did not make changes nothing and tells pass 0. Any other answer ends
/// the connection, the state kept.
fn craft_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  crafted crafted: craft.Crafted,
  facts facts: unit_facts.Facts,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.StacksMade(made:) ->
      craft_saved(
        state:,
        rules:,
        now:,
        crafted:,
        facts:,
        made:,
        outcome: craft_spell.Passed(craft_spell.NoHint),
        before_result: [],
      )
    store.ItemsNotSaved ->
      craft_refused(
        state:,
        schematic: crafted.schematic_id,
        why: "a later login holds the character, or the bags, the satchel or the experience are not as held",
      )
    store.SaveRefused(constraint:) ->
      craft_refused(
        state:,
        schematic: crafted.schematic_id,
        why: "the store refused it by the constraint " <> constraint,
      )
    store.ItemMade(..)
    | store.ItemsSaved
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      items_answer_ends(
        state:,
        named: "the craft of the schematic "
          <> int.to_string(crafted.schematic_id),
        answer:,
        held: "the bags, the satchel and the experience",
        asked: "a craft",
      )
  }
}

/// The saved craft: the state changes, and the client is told in order.
fn craft_saved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  crafted crafted: craft.Crafted,
  facts facts: unit_facts.Facts,
  made made: List(HeldItem),
  outcome outcome: craft_spell.Outcome,
  before_result before_result: List(Frame),
) -> #(State, List(Out)) {
  let held_before = state.items
  let placed = crafted.placed
  let items =
    list.append(
      inventory.grown(
        items: inventory.lowered(items: held_before, taken: crafted.taken),
        grow: placed.grow,
      ),
      made,
    )
  let state =
    achievements_owed_by(
      state:,
      rules:,
      subjects: list.repeat(
        achievement_earn.ItemCrafted(item2_id: placed.item2_id.value),
        crafted.crafts,
      ),
    )
  let #(state, joined, experience_told) =
    earned(
      state:,
      rules:,
      entry: crafted.entry,
      experience_after: crafted.experience_after,
      satchel: crafted.satchel,
    )
  let unix_ms = step.unix_milliseconds(now:)
  let reason = item_frame.crafting
  let frames =
    list.flatten([
      list.map(crafted.taken, fn(stack) {
        inventory.lowered_frame(stack:, reason:)
      }),
      item_frame.grown_then_made_frames(
        tables: rules.tables,
        grow: placed.grow,
        made:,
        now_unix_ms: unix_ms,
        reason:,
      ),
      character_frame.supply_satchel_frames(changes: crafted.satchel),
      experience_told,
      before_result,
      [
        case outcome {
          craft_spell.Passed(hint:) ->
            craft_spell.passed_frame(
              schematic_id: crafted.schematic_id,
              item2_id: placed.item2_id.value,
              experience: crafted.experience_after - crafted.entry.experience,
              hint:,
            )
          craft_spell.Failed ->
            craft_spell.failed_item_frame(
              schematic_id: crafted.schematic_id,
              item2_id: placed.item2_id.value,
              experience: crafted.experience_after - crafted.entry.experience,
            )
        },
      ],
    ])
  earned_left(
    state:,
    rules:,
    now:,
    facts:,
    held_before:,
    items:,
    joined:,
    frames:,
  )
}

/// What a saved craft or gather does to the satchel and the book: the state, which owes the tier
/// the experience reached to the achievements, whether that tier joined a recipe, and the 0x860
/// when the experience moved.
fn earned(
  state state: State,
  rules rules: Rules,
  entry entry: store.HeldTradeskill,
  experience_after experience_after: Int,
  satchel satchel: List(store.MaterialChange),
) -> #(State, Bool, List(Frame)) {
  let gained = store.HeldTradeskill(..entry, experience: experience_after)
  let state =
    State(
      ..state,
      materials: supply_satchel.after(held: state.materials, changes: satchel),
      tradeskills: tradeskill_book.applied(book: state.tradeskills, changes: [
        gained,
      ]),
    )
  let #(state, joined) = auto_recipes_joined(state:, rules:)
  case experience_after == entry.experience {
    True -> #(state, joined, [])
    False -> #(
      tiers_owed(state:, rules:, changes: [gained]),
      joined,
      profession_frames(state:, rules:, entries: [gained]),
    )
  }
}

/// What the profession records say of the character's talents.
fn talents_of(
  state state: State,
  rules rules: Rules,
) -> tradeskill_book.Talents {
  talents.of(
    achievements: state.achievements,
    picks: state.talent_picks,
    tables: rules.tables,
  )
}

/// What follows a change of the picks: the client's whole list of bonuses, an empty one too,
/// and for a circuit craft held its 0x0854 again, on which the craft window redraws the limits
/// the bonuses change (0x084C alone redraws nothing).
fn bonuses_told(state state: State, rules rules: Rules) -> List(Frame) {
  [
    talent_bonus.frame(bonuses: bonuses_of(state:, rules:)),
    ..grid_craft.redrawn(current: state.grid_craft.current)
  ]
}

/// The bonuses of the talents the state holds.
fn bonuses_of(state state: State, rules rules: Rules) -> talent_bonus.Bonuses {
  talent_bonus.of(picks: state.talent_picks, tables: rules.tables)
}

/// One 0x0860 for each of the entries, with the talents the state holds.
fn profession_frames(
  state state: State,
  rules rules: Rules,
  entries entries: List(store.HeldTradeskill),
) -> List(Frame) {
  // Most achievement saves raise no point, so the talents are worked out only for a frame.
  use <- bool.guard(when: list.is_empty(entries), return: [])
  let talents = talents_of(state:, rules:)
  list.map(entries, fn(entry) { tradeskill_book.frame(entry:, talents:) })
}

/// The 0x0860 of the tradeskill as the state holds it, none for one the character does not hold.
fn profession_told(
  state state: State,
  rules rules: Rules,
  tradeskill_id tradeskill_id: Int,
) -> List(Frame) {
  profession_frames(
    state:,
    rules:,
    entries: list.filter(state.tradeskills, fn(entry) {
      entry.tradeskill_id == tradeskill_id
    }),
  )
}

/// The state that owes the achievements the tiers the tradeskills of `changes` hold.
fn tiers_owed(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldTradeskill),
) -> State {
  achievements_owed_by(
    state:,
    rules:,
    subjects: achievement_stands.tiers_reached(
      book: state.tradeskills,
      changes:,
      tables: rules.tables,
    ),
  )
}

/// What a saved craft or gather leaves: the unit writes the frames once it holds the items
/// (`items_left`). Recipes that joined with no item changed still reach the unit's copy, which
/// then carries the frames.
fn earned_left(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  held_before held_before: List(HeldItem),
  items items: List(HeldItem),
  joined joined: Bool,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(state, joined_copy, frames) = case joined && items == held_before {
    True -> {
      let #(state, copied, _) = items_copied(state:, items:, before: frames)
      #(state, copied, [])
    }
    False -> #(state, [], frames)
  }
  let #(state, left) =
    items_left(
      state:,
      rules:,
      now:,
      facts:,
      seq: None,
      left: ItemsLeft(
        logs: [],
        frames:,
        items:,
        currencies: state.currencies,
        buyback: state.buyback,
        spend_answered: None,
        timer: fn(held) { items_timer(before: held_before, after: held, now:) },
      ),
    )
  #(state, list.append(joined_copy, left))
}

/// 0x851, 0x84a or 0x84d: a start and an additive the rule refuses change nothing and the
/// client is told the craft it holds; an accepted one waits for the store, and so does the
/// intent. An additive draws where it lands first. An abandon with no craft held is answered at
/// once.
fn grid_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: grid_craft.Asked,
) -> #(State, List(Out)) {
  case asked {
    grid_craft.Starts(press:) ->
      case
        grid_craft.start(
          at: grid_at(state:, rules:, station: press.station_unit_id, facts:),
          current: state.grid_craft.current,
          press:,
          book: state.tradeskills,
          known: state.schematics,
          materials: state.materials,
          items: state.items,
          bonuses: bonuses_of(state:, rules:),
        )
      {
        Error(why) ->
          grid_unchanged(
            state:,
            seq:,
            what: "the start of a grid craft of the schematic "
              <> int.to_string(press.schematic_id),
            why: grid_craft.refusal_text(why),
          )
        Ok(start) ->
          craft_start_asked(state:, rules:, start:, facts:, seq: Some(seq))
      }
    grid_craft.Adds(press:) ->
      case
        grid_craft.addition(
          at: grid_at(state:, rules:, station: press.station_unit_id, facts:),
          state: state.grid_craft,
          press:,
          currencies: state.currencies,
        )
      {
        Error(why) ->
          grid_unchanged(
            state:,
            seq:,
            what: "the additive item " <> int.to_string(press.additive_item2_id),
            why: grid_craft.refusal_text(why),
          )
        Ok(addition) ->
          draws_or(
            state:,
            count: grid_craft.landing_bytes,
            waiting: character.WaitingAdditive(addition:, seq:),
            otherwise: fn(_) { panic as "an additive's landing takes entropy" },
          )
      }
    grid_craft.Abandons ->
      case state.grid_craft.current {
        None ->
          grid_unchanged(
            state:,
            seq:,
            what: "the abandon of a grid craft",
            why: grid_craft.refusal_text(grid_craft.NoCraft),
          )
        Some(held) ->
          grid_saves(
            state:,
            save: grid_craft.SavingAbandon(craft: held, seq:),
            request: store.AbandonCraft(
              account_id: rules.account_id,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
              craft_id: held.craft_id,
              additive_count: held.additive_count,
            ),
          )
      }
  }
}

fn grid_at(
  state state: State,
  rules rules: Rules,
  station station: Int,
  facts facts: unit_facts.Facts,
) -> grid_craft.At {
  grid_craft.At(
    window: state.window,
    station:,
    player: standing_of(state:, place: facts.place),
    facts:,
    tables: rules.tables,
  )
}

fn grid_saves(
  state state: State,
  save save: grid_craft.Save,
  request request: store.GridCraftRequest,
) -> #(State, List(Out)) {
  asks_store(
    state:,
    request: store.GridCraft(request:),
    kind: character_ask.GridCrafting(save:),
  )
}

/// A grid craft intent that changes nothing: the log says why and the client is told 0x854 with
/// the craft it holds, never 0x853, which clears the client's craft.
fn grid_unchanged(
  state state: State,
  seq seq: Int,
  what what: String,
  why why: String,
) -> #(State, List(Out)) {
  intent_settled(
    state:,
    seq:,
    before: [grid_nothing_line(what:, why:)],
    frames: [grid_craft.frame(current: state.grid_craft.current)],
    told: quiet,
    copied: [],
  )
}

/// A grid finish, or a circuit craft's start or finish, that makes nothing: a craft held stays,
/// and the client is told of it as after any other refusal.
fn grid_unfinished(
  state state: State,
  what what: String,
  why why: String,
) -> #(State, List(Out)) {
  let #(state, written) =
    writing(state:, frames: [
      grid_craft.frame(current: state.grid_craft.current),
    ])
  #(state, [grid_nothing_line(what:, why:), ..written])
}

fn grid_nothing_line(what what: String, why why: String) -> Out {
  Log(level: LogWarning, text: what <> " changed nothing: " <> why)
}

/// The host drew where the additive lands: the store is asked for the credits and the marker.
fn additive_drawn(
  state state: State,
  rules rules: Rules,
  addition addition: grid_craft.Addition,
  seq seq: Int,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let held = addition.craft
  let added =
    store.CurrentCraft(
      ..held,
      additive_count: held.additive_count + 1,
      marker: grid_craft.landed(
        marker: held.marker,
        additive: addition.additive,
        entropy:,
      ),
    )
  let credits = currency.credits(currencies: state.currencies)
  let credits_after = credits - addition.price
  grid_saves(
    state:,
    save: grid_craft.SavingAdditive(craft: added, credits_after:, seq:),
    request: store.AddAdditive(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      craft_id: held.craft_id,
      additive_count: held.additive_count,
      credits_held: credits,
      credits_after:,
      marker: added.marker,
    ),
  )
}

/// What the unit tells of the grid finish cast: a cast that begins pins the craft held, one
/// that breaks lets it go, and one that lands finishes the craft it is pinned to.
fn grid_finish_told(
  state state: State,
  rules rules: Rules,
  now now: Now,
  cast cast: craft_spell.FinishCast,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let client_cast_id = cast.client_cast_id
  let unpinned =
    State(
      ..state,
      grid_craft: grid_craft.unpinned(state: state.grid_craft, client_cast_id:),
    )
  case cast.event {
    craft_spell.Began(tradeskill_schematic2_id:) ->
      case
        grid_craft.began(
          state: state.grid_craft,
          client_cast_id:,
          schematic_id: tradeskill_schematic2_id,
          circuit: None,
        )
      {
        Ok(grid) -> #(State(..state, grid_craft: grid), [])
        Error(Nil) ->
          grid_unfinished(
            state:,
            what: "the finish cast of the schematic "
              <> int.to_string(tradeskill_schematic2_id),
            why: "the character holds no grid craft of it",
          )
      }
    craft_spell.BeganCircuit(press:) ->
      circuit_began(state:, rules:, now:, client_cast_id:, press:, facts:)
    craft_spell.Broke -> #(unpinned, [])
    craft_spell.Landed(station_unit_id:) ->
      case grid_craft.pinned(state: state.grid_craft, client_cast_id:) {
        Error(Nil) -> #(unpinned, [
          grid_nothing_line(
            what: "a grid or circuit finish cast that landed",
            why: "no craft held is pinned to it",
          ),
        ])
        // `pinned` found the pin, so it is this cast's.
        Ok(held) ->
          case state.grid_craft.finishing {
            Some(grid_craft.Finishing(circuit: Some(press), ..)) ->
              circuit_landed(
                state: unpinned,
                rules:,
                now:,
                held:,
                press:,
                station: station_unit_id,
                facts:,
              )
            Some(grid_craft.Finishing(circuit: None, ..)) | None ->
              grid_finished(
                state: unpinned,
                rules:,
                now:,
                held:,
                station: station_unit_id,
                facts:,
              )
          }
      }
  }
}

/// The finish of the craft `held`: the store is asked once for the end of the craft, the item
/// and the experience.
fn grid_finished(
  state state: State,
  rules rules: Rules,
  now now: Now,
  held held: store.CurrentCraft,
  station station: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case
    grid_craft.finish(
      at: grid_at(state:, rules:, station:, facts:),
      craft: held,
      book: state.tradeskills,
      known: state.schematics,
      materials: state.materials,
      items: state.items,
      currencies: state.currencies,
      logged: state.logged,
      now_unix_ms: step.unix_milliseconds(now:),
      places: places_of(state:),
      distances: discovery.HintDistances(
        hot: rules.numbers.craft_hot_distance,
        warm: rules.numbers.craft_warm_distance,
      ),
    )
  {
    Error(why) ->
      grid_unfinished(
        state:,
        what: "the finish of the grid craft of the schematic "
          <> int.to_string(held.tradeskill_schematic2_id),
        why: grid_craft.refusal_text(why),
      )
    Ok(grid_craft.Finished(crafted:, found:, centres:, ..) as finished) ->
      grid_saves(
        state: State(..state, logged: crafted.logged),
        save: grid_craft.SavingFinish(finished:, craft: held, facts:),
        request: store.FinishCraft(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          craft_id: held.craft_id,
          additive_count: held.additive_count,
          tradeskill_id: crafted.tradeskill_id,
          experience: crafted.entry.experience,
          experience_after: crafted.experience_after,
          satchel_in: crafted.satchel,
          placed: [crafted.placed],
          centres:,
          found:,
        ),
      )
  }
}

/// The store answered a save of a grid craft. A save it did not make changes nothing, and the
/// client is told the craft it holds.
fn grid_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  save save: grid_craft.Save,
  answer answer: store.GridCraftAnswer,
) -> #(State, List(Out)) {
  let ended =
    State(..state, grid_craft: grid_craft.State(current: None, finishing: None))
  case answer, save {
    store.CraftNotSaved, _ ->
      grid_not_saved(
        state:,
        save:,
        why: "a later login holds the character, or a row is not as held",
      )
    store.CraftRefused(constraint:), _ ->
      grid_not_saved(
        state:,
        save:,
        why: "the store refused it by the constraint " <> constraint,
      )
    store.CraftStarted(craft_id:), grid_craft.SavingStart(start:, facts:, seq:)
    -> grid_started(state:, rules:, now:, start:, facts:, seq:, craft_id:)
    store.CraftFinished(made:),
      grid_craft.SavingCircuit(crafted:, outcome:, credits_after:, facts:, ..)
    ->
      circuit_crafted(
        state: ended,
        rules:,
        now:,
        crafted:,
        outcome:,
        credits_after:,
        facts:,
        made:,
      )
    store.AdditiveAdded, grid_craft.SavingAdditive(craft:, credits_after:, seq:)
    -> grid_added(state:, craft:, credits_after:, seq:)
    store.CraftFinished(made:), grid_craft.SavingFinish(finished:, facts:, ..)
    -> grid_crafted(state: ended, rules:, now:, finished:, facts:, made:)
    store.CraftAbandoned, grid_craft.SavingAbandon(seq:, ..) ->
      intent_settled(
        state: ended,
        seq:,
        before: [],
        frames: [grid_craft.frame(current: None)],
        told: quiet,
        copied: [],
      )
    store.CraftStarted(..), _
    | store.AdditiveAdded, _
    | store.CraftFinished(..), _
    | store.CraftAbandoned, _
    -> panic as "the store answers a grid craft save with that save's end"
  }
}

/// The saved finish: the circles stored with it are the character's, a hidden recipe it found
/// is learned and told with its circle before the 0x853, which clears the client's craft, and
/// then what any saved craft does.
fn grid_crafted(
  state state: State,
  rules rules: Rules,
  now now: Now,
  finished finished: grid_craft.Finished,
  facts facts: unit_facts.Facts,
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let grid_craft.Finished(crafted:, hint:, found:, centres:) = finished
  let state =
    State(
      ..state,
      hidden_centres: dict.merge(
        state.hidden_centres,
        discovery.stored_centres(held: centres),
      ),
    )
  let #(state, logs, learned) =
    recipes_taught(
      state:,
      rules:,
      teaches: option.values([found]),
      because: "a grid craft's finish",
    )
  let #(state, outs) =
    craft_saved(
      state:,
      rules:,
      now:,
      crafted:,
      facts:,
      made:,
      outcome: craft_spell.Passed(hint),
      before_result: learned,
    )
  #(state, list.append(logs, outs))
}

/// The saved finish of a circuit craft: the credits leave, and then what any saved craft does,
/// its 0x853 passed or not.
fn circuit_crafted(
  state state: State,
  rules rules: Rules,
  now now: Now,
  crafted crafted: craft.Crafted,
  outcome outcome: craft_spell.Outcome,
  credits_after credits_after: Int,
  facts facts: unit_facts.Facts,
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let state =
    State(
      ..state,
      currencies: currency.with_amount(
        currencies: state.currencies,
        currency_type_id: currency.credits_type,
        total: credits_after,
      ),
    )
  craft_saved(
    state:,
    rules:,
    now:,
    crafted:,
    facts:,
    made:,
    outcome:,
    before_result: [
      currency.changed_frame(
        currency_type_id: currency.credits_type,
        total: credits_after,
      ),
    ],
  )
}

fn grid_not_saved(
  state state: State,
  save save: grid_craft.Save,
  why why: String,
) -> #(State, List(Out)) {
  let what = grid_craft.save_text(save)
  case save {
    grid_craft.SavingStart(seq: Some(seq), ..)
    | grid_craft.SavingAdditive(seq:, ..)
    | grid_craft.SavingAbandon(seq:, ..) ->
      grid_unchanged(state:, seq:, what:, why:)
    grid_craft.SavingStart(seq: None, ..)
    | grid_craft.SavingFinish(..)
    | grid_craft.SavingCircuit(..) -> grid_unfinished(state:, what:, why:)
  }
}

/// The saved start: the materials leave the bags and the satchel and the craft is the
/// character's, its marker in the middle.
fn grid_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  start start: grid_craft.Start,
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
  craft_id craft_id: Int,
) -> #(State, List(Out)) {
  let held_before = state.items
  let current =
    Some(store.CurrentCraft(
      craft_id:,
      tradeskill_schematic2_id: start.schematic_id,
      craft_count: start.count,
      additive_count: 0,
      marker: grid_point.origin,
      socket_groups: start.socket_groups,
    ))
  let state =
    State(
      ..state,
      materials: supply_satchel.after(
        held: state.materials,
        changes: start.satchel,
      ),
      grid_craft: grid_craft.State(current:, finishing: None),
    )
  items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq:,
    left: ItemsLeft(
      logs: [],
      frames: list.flatten([
        list.map(start.taken, fn(stack) {
          inventory.lowered_frame(stack:, reason: item_frame.crafting)
        }),
        character_frame.supply_satchel_frames(changes: start.satchel),
        [grid_craft.frame(current:)],
      ]),
      items: inventory.lowered(items: held_before, taken: start.taken),
      currencies: state.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(held) { items_timer(before: held_before, after: held, now:) },
    ),
  )
}

/// The saved additive: the credits leave and the marker moves.
fn grid_added(
  state state: State,
  craft craft: store.CurrentCraft,
  credits_after credits_after: Int,
  seq seq: Int,
) -> #(State, List(Out)) {
  let current = Some(craft)
  intent_settled(
    state: State(
      ..state,
      grid_craft: grid_craft.State(..state.grid_craft, current:),
      currencies: currency.with_amount(
        currencies: state.currencies,
        currency_type_id: currency.credits_type,
        total: credits_after,
      ),
    ),
    seq:,
    before: [],
    frames: [
      currency.changed_frame(
        currency_type_id: currency.credits_type,
        total: credits_after,
      ),
      grid_craft.frame(current:),
    ],
    told: quiet,
    copied: [],
  )
}

/// A harvest node the player broke (genesis_prime/character/tradeskill/gather): the host
/// draws the entropy the node's roll takes.
fn gather_taken(
  state state: State,
  rules rules: Rules,
  gathered gathered: harvest_node.Gathered,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case
    gather.draw_bytes(tables: rules.tables, harvest: rules.harvest, gathered:)
  {
    Error(why) -> #(state, [nothing_gathered(why)])
    Ok(count) ->
      draws_or(
        state:,
        count:,
        waiting: character.WaitingGather(gathered:, facts:),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

fn nothing_gathered(why: gather.Nothing) -> Out {
  Log(
    level: LogWarning,
    text: "nothing is gathered: " <> gather.describe(nothing: why),
  )
}

/// The host drew the entropy of a gather: what the node gives is asked of the store as one
/// write, which takes nothing.
fn gather_drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  gathered gathered: harvest_node.Gathered,
  facts facts: unit_facts.Facts,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  let decided =
    gather.decide(
      tables: rules.tables,
      harvest: rules.harvest,
      gathered:,
      held: gather.Held(
        book: state.tradeskills,
        materials: state.materials,
        items: state.items,
        currencies: state.currencies,
        logged: state.logged,
      ),
      now_unix_ms: step.unix_milliseconds(now:),
      entropy:,
    )
  case decided {
    Error(why) -> #(state, [nothing_gathered(why)])
    Ok(gather.Decided(gain:, lines:, logged:)) -> {
      let #(state, asked) =
        asks_store(
          state: State(..state, logged:),
          request: store.Items(store.CraftItem(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_id: gain.entry.tradeskill_id,
            experience: gain.entry.experience,
            experience_after: gain.experience_after,
            taken: [],
            satchel: gain.satchel,
            placed: gain.placed,
          )),
          kind: character_ask.Gathering(gain:, facts:),
        )
      let lines = list.map(lines, fn(text) { Log(level: LogWarning, text:) })
      #(state, list.append(lines, asked))
    }
  }
}

/// The store answered a gather. Saved: the satchel's counts, the grown and made stacks and the
/// experience, told in that order. A save the store did not make changes and tells nothing, with
/// one warning. Any other answer ends the connection, the state kept.
fn gather_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  gain gain: gather.Gain,
  facts facts: unit_facts.Facts,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.StacksMade(made:) ->
      gather_saved(state:, rules:, now:, gain:, facts:, made:)
    store.ItemsNotSaved -> #(state, [
      Log(
        level: LogWarning,
        text: "the gather was not saved: a later login holds the character, or the bags, the satchel or the experience are not as held",
      ),
    ])
    store.SaveRefused(constraint:) -> #(state, [
      Log(
        level: LogWarning,
        text: "the gather was not saved: the store refused it by the constraint "
          <> constraint,
      ),
    ])
    store.ItemMade(..)
    | store.ItemsSaved
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      items_answer_ends(
        state:,
        named: "the gather of a harvest node",
        answer:,
        held: "the bags, the satchel and the experience",
        asked: "a gather",
      )
  }
}

fn gather_saved(
  state state: State,
  rules rules: Rules,
  now now: Now,
  gain gain: gather.Gain,
  facts facts: unit_facts.Facts,
  made made: List(HeldItem),
) -> #(State, List(Out)) {
  let held_before = state.items
  let grow = list.flat_map(gain.placed, fn(placed) { placed.grow })
  let items = list.append(inventory.grown(items: held_before, grow:), made)
  let #(state, joined, experience_told) =
    earned(
      state:,
      rules:,
      entry: gain.entry,
      experience_after: gain.experience_after,
      satchel: gain.satchel,
    )
  let frames =
    list.flatten([
      character_frame.supply_satchel_frames(changes: gain.satchel),
      item_frame.grown_then_made_frames(
        tables: rules.tables,
        grow:,
        made:,
        now_unix_ms: step.unix_milliseconds(now:),
        reason: vendor_purchase.loot_reason,
      ),
      experience_told,
    ])
  earned_left(
    state:,
    rules:,
    now:,
    facts:,
    held_before:,
    items:,
    joined:,
    frames:,
  )
}

/// The client's unlock request for an item (0x0400), decided by `generic_unlock.decide`. A place
/// the client's own lookup never finds an item at is logged and answered with nothing. An item
/// with no set, and one whose entries the account holds, are answered with the result 2 and 0.
/// Any other asks the store to use up one of the item and give the account its entries together;
/// the frames wait for the answer.
fn generic_unlock_requested(
  state state: State,
  rules rules: Rules,
  request request: GenericUnlockRequest,
) -> #(State, List(Out)) {
  let place = request.place
  let answered = generic_unlock_result_told(state:, result: _)
  use <- unless_offered(
    state:,
    guids: guid_at(state:, place:),
    refused: fn(guid) { writing(state:, frames: [busy_frame(guid)]) },
  )
  case
    generic_unlock.decide(
      tables: rules.tables,
      items: state.items,
      held: state.generic_unlocks,
      place:,
    )
  {
    generic_unlock.NotSent -> #(state, [
      Log(
        level: LogWarning,
        text: "the generic unlock request names the location "
          <> int.to_string(place.location)
          <> ", where the client's lookup of a held item finds none, so the client never sends it",
      ),
    ])
    generic_unlock.Invalid -> answered(generic_unlock.result_invalid)
    generic_unlock.AlreadyHeld ->
      answered(generic_unlock.result_already_acquired)
    generic_unlock.Grants(item:, entries:) ->
      generic_unlock_asked(state:, rules:, item:, entries:)
  }
}

/// The client's choice about a challenge (0x00C5): a choice the state does not allow gets no frame,
/// and a choice the client's own code never sends ends the connection.
fn challenge_chosen(
  state state: State,
  rules rules: Rules,
  now now: Now,
  challenge_id challenge_id: Int,
  choice choice: Int,
) -> #(State, List(Out)) {
  case
    challenge.chosen(
      tables: rules.tables,
      book: state.challenges,
      owner: track_owner(state:),
      now_ms: now.monotonic_ms,
      challenge_id:,
      choice:,
    )
  {
    challenge.Taken(step:) ->
      challenge_stepped(
        state:,
        now:,
        before: challenge.next_deadline(state.challenges),
        step:,
      )
    challenge.Refused(why:) -> #(state, [
      Log(
        level: LogDebug,
        text: "a challenge choice "
          <> int.to_string(choice)
          <> " for challenge "
          <> int.to_string(challenge_id)
          <> " was refused: "
          <> why,
      ),
    ])
    challenge.Malformed(why:) -> #(state, [
      Breaks(
        text: "a challenge choice "
        <> int.to_string(choice)
        <> " for challenge "
        <> int.to_string(challenge_id)
        <> " the client's own code does not send: "
        <> why,
      ),
    ])
  }
}

/// The book a challenge step left, its frames, the deadline timer moved from the deadline `before`
/// (none when the timer has just fired) to the book's, and a line for the log of each reward that
/// could not be sent.
fn challenge_stepped(
  state state: State,
  now now: Now,
  before before: Option(Int),
  step step: challenge.Step,
) -> #(State, List(Out)) {
  let state = State(..state, challenges: step.book)
  let #(state, written) = writing(state:, frames: step.frames)
  let moves =
    deadline_timer.moved(
      before:,
      after: challenge.next_deadline(step.book),
      now_ms: now.monotonic_ms,
    )
  #(
    state,
    list.flatten([
      written,
      list.map(moves, fn(move) { MovesDeadline(timer: OfChallenge, move:) }),
      list.map(step.unsent, fn(text) { Log(level: LogWarning, text:) }),
    ]),
  )
}

/// The character the reward track of a completed challenge is chosen for.
fn track_owner(state state: State) -> TrackOwner {
  TrackOwner(
    character_number: store.character_id_number(state.loaded.character_id),
    class_id: state.loaded.class_id.value,
    faction_id: state.loaded.faction_id,
  )
}

/// A zone the client reported: its challenges are the client's list.
fn challenge_entered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  world_zone_id world_zone_id: Int,
) -> #(State, List(Out)) {
  challenge_stepped(
    state:,
    now:,
    before: challenge.next_deadline(state.challenges),
    step: challenge.entered_zone(
      tables: rules.tables,
      book: state.challenges,
      owner: track_owner(state:),
      now_ms: now.monotonic_ms,
      world_zone_id:,
    ),
  )
}

/// The frame of a 0x0985 with `result`, told to the client alone.
fn generic_unlock_result_told(
  state state: State,
  result result: Int,
) -> #(State, List(Out)) {
  event_outs(
    state:,
    told: Told(..quiet, frames: [generic_unlock.result_frame(result:)]),
  )
}

/// The store is asked to use up one of `item` and give the account `entries`. An item whose row
/// takes nothing to use up is a gap: the grant is not saved without a use, so it is answered as
/// invalid and logged.
fn generic_unlock_asked(
  state state: State,
  rules rules: Rules,
  item item: HeldItem,
  entries entries: List(Int),
) -> #(State, List(Out)) {
  case spend_of_row(tables: rules.tables, item:) {
    Error(error) -> #(state, [
      Breaks(
        text: "the item row of the generic unlock of the item "
        <> int.to_string(item.item_guid)
        <> " is missing: "
        <> string.inspect(error),
      ),
    ])
    Ok(spend) -> {
      case
        item_charge.request(
          spend:,
          item:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          gives: ItemGives(..item_gives.nothing, account_unlocks: entries),
        )
      {
        Some(request) ->
          asks_store(
            state:,
            request:,
            kind: character_ask.UnlockingGeneric(item:, spend:, entries:),
          )
        None -> {
          let #(state, told) =
            generic_unlock_result_told(
              state:,
              result: generic_unlock.result_invalid,
            )
          #(state, [
            Log(
              level: LogWarning,
              text: "the item "
                <> int.to_string(item.item_guid)
                <> " has a generic unlock but its row holds no charges to use up, so the unlock is not given",
            ),
            ..told
          ])
        }
      }
    }
  }
}

/// The store answered the generic unlock of `item`. Saved: the item is lowered or removed in the
/// character's items, the account holds the entries, and the client is told the item's change,
/// each entry (0x0982) and the result 1, in that order, and the use of the item is owed to the
/// achievements whose type 80 slots list it. Any other answer ends the connection, the state kept.
fn generic_unlock_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  item item: HeldItem,
  spend spend: item_charge.Spend,
  entries entries: List(Int),
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.ItemsSaved -> {
      let before = state.items
      let #(items, item_frame) = item_charge.spent(items: before, item:, spend:)
      let held =
        list.append(
          state.generic_unlocks,
          list.filter(entries, fn(entry) {
            !list.contains(state.generic_unlocks, entry)
          }),
        )
      let state =
        achievements_owed_by(
          state: State(..state, items:, generic_unlocks: held),
          rules:,
          subjects: [achievement_earn.ItemUsed(item.item2_id.value)],
        )
      let #(state, copied, _) = items_copied(state:, items:, before: [])
      let #(state, told) =
        event_outs(
          state:,
          told: Told(
            ..quiet,
            frames: list.append(
              option.values([item_frame]),
              generic_unlock.granted_frames(entries:),
            ),
          ),
        )
      #(
        state,
        list.flatten([copied, told, items_timer(before:, after: items, now:)]),
      )
    }
    store.ItemsNotSaved
    | store.SaveRefused(..)
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..)
    | store.CurrencySet(..) ->
      items_answer_ends(
        state:,
        named: "the generic unlock of the item "
          <> int.to_string(item.item_guid),
        answer:,
        held: "the item or the account's unlocks",
        asked: "a generic unlock",
      )
  }
}
