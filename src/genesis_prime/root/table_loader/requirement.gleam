//// The rows the server requires of the client's tables: columns whose ids
//// must all have a row in another table, checked at load.

import genesis_prime/character/challenge/challenge
import genesis_prime/character/character_state
import genesis_prime/character/costume/costume
import genesis_prime/character/costume/dye
import genesis_prime/character/flight_purchase
import genesis_prime/character/guild/founding
import genesis_prime/character/guild/guild_bank
import genesis_prime/character/guild/guild_banner
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/path_gain
import genesis_prime/character/path_mission
import genesis_prime/character/path_window
import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/quest_start_item
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/quest/rotation_essence_reward
import genesis_prime/character/residence/decor
import genesis_prime/character/stylist/stylist
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/start_place
import genesis_prime/link/dropped
import genesis_prime/map/duel
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/creature/bind_creature
import genesis_prime/shared/item/appearance
import genesis_prime/shared/item/durability
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/rune_cost
import genesis_prime/shared/item/rune_effects
import genesis_prime/shared/item/rune_fit
import genesis_prime/shared/item/sent_words
import genesis_prime/shared/player/departures
import genesis_prime/shared/player/level
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/tradeskill/talent_bonus
import genesis_prime/shared/unit/pinata_look
import genesis_prime/unit/spell/class_attack
import gleam/list

/// Each required column. A feature that follows a column adds it here, with
/// the evidence that the client reads it.
/// - The start places of the starts of each race and faction, each a row of
///   WorldLocation2 (genesis_prime/data/world/start_place).
/// - GameFormula row 145 and the XpPerLevel records to the highest level
///   (genesis_prime/shared/player/level).
/// - A Class row for each playable class (genesis_prime/character/character_state).
/// - The CustomizationParameter row of each CustomizationParameterMap row and
///   the CharacterCustomizationLabel row of each label of an indexed
///   CharacterCustomization row (genesis_prime/shared/item/appearance).
/// - GameFormula row 2375, the longest event text the client sends
///   (genesis_prime/link/dropped).
/// - The Prerequisite row of each Item2 and ItemSpecial that names one, and the
///   ItemSpecial row of each Item2 that names one (genesis_prime/shared/item/item_property).
/// - A Race row for each playable race, whose hitRadius a quest giver's reach counts
///   (genesis_prime/shared/combat/hit_radius).
/// - GameFormula row 1026, the fraction of the buy price an item sells for
///   (genesis_prime/character/vendor/vendor_sale).
/// - GameFormula row 559, what gear holds above its power level and the share of its price a
///   repair costs (genesis_prime/shared/item/durability).
/// - GameFormula row 530, the exponent of a quest's credits, and row 1193, the points of a
///   contract (genesis_prime/character/quest/quest_turn_in).
/// - The Creature2, QuestObjective, Quest2 and WorldLocation2 rows of the four departures
///   terminals (genesis_prime/shared/player/departures).
/// - The Creature2 row of each creature a collect objective's reward pane lists
///   (genesis_prime/character/quest/collect_source).
/// - The Quest2 row of each quest an Item2 row starts by `quest2IdActivation`
///   (genesis_prime/character/quest/quest_start_item).
/// - The BindPoint row of each Creature2 row whose bindPointId is not 0
///   (genesis_prime/shared/creature/bind_creature).
/// - The AccountCurrencyType row of each RewardRotationEssence row, the currency a rotation
///   essence reward adds to (genesis_prime/character/quest/rotation_essence_reward).
/// - The PathLevel row of each path's highest level (genesis_prime/character/path_gain).
/// - GameFormula row 378, one completed path mission's experience
///   (genesis_prime/character/path_mission).
/// - GameFormula row 2365 and the AccountCurrencyType row of the Service Token, the cost and
///   the currency of a path unlock (genesis_prime/character/path_window).
/// - The Creature2 row of each chest creature a LootPinataInfo row names
///   (genesis_prime/shared/unit/pinata_look).
/// - No Spell4CCConditions row asks for a held state: ccStateFlagsRequired is 0
///   (genesis_prime/shared/spell/crowd_control).
/// - A Class row for each playable class and a Spell4 row for each of its two attack spells
///   (genesis_prime/unit/spell/class_attack).
/// - GameFormula rows 860 to 863, the price of a send, and row 237, the reach of a mailbox
///   (genesis_prime/character/mail/mail).
/// - The ChallengeTier row of each tier a Challenge row names, its TargetGroup row and its
///   RewardTrack row (genesis_prime/character/challenge/challenge).
/// - GameFormula row 952, the factor of a flight's fare (genesis_prime/character/flight_purchase).
/// - GameFormula rows 1044 and 764, the level and the cost of a guild
///   (genesis_prime/character/guild/founding).
/// - The GuildPerk rows of the five bank tabs, and GameFormula rows 744 and 1020, a guild's
///   cap of influence and its daily bonus (genesis_prime/character/guild/guild_bank).
/// - GameFormula rows 1307, 1310 and 1323, the transport spells, the fare's constants and the
///   nearest distance of a rapid transport (genesis_prime/shared/spell/rapid_transport).
/// - GameFormula row 1024, the lowest power level with rune slots, and the ItemQuality row of
///   each armor and weapon (genesis_prime/shared/item/sent_words).
/// - No rune of the tables has two properties (genesis_prime/shared/item/rune_fit).
/// - The ItemSet row of each ItemRuneInstance that names one, the ItemSetBonus row of each
///   bonus a set names, and the Spell4 and UnitProperty2 rows each bonus names
///   (genesis_prime/shared/item/rune_effects).
/// - GameFormula row 1229, the step, limit and unit of a circuit craft's charges
///   (genesis_prime/shared/tradeskill/circuit).
/// - The TradeskillBonus row of each bonus a TradeskillTalentTier row offers
///   (genesis_prime/shared/tradeskill/talent_bonus).
/// - GameFormula rows 1203 and 1204, the most looks an account unlocks and the price of one
///   (genesis_prime/character/costume/costume).
/// - GameFormula rows 1175 and 1176, what moved bones cost at a stylist and the tokens of a
///   change (genesis_prime/character/stylist/stylist).
/// - GameFormula rows 896 and 953, a duel's countdown and the time to come back to its
///   circle, and the Creature2 rows of its two flags (genesis_prime/map/duel).
pub fn all() -> List(store.Requirement) {
  list.flatten([
    departures.requirements(),
    crowd_control.requirements(),
    [start_place.requirement()],
    level.requirements(),
    character_state.requirements(),
    appearance.requirements(),
    dropped.requirements(),
    item_property.requirements(),
    hit_radius.requirements(),
    class_attack.requirements(),
    decor.requirements(),
    vendor_sale.requirements(),
    durability.requirements(),
    quest_turn_in.requirements(),
    collect_source.requirements(),
    quest_start_item.requirements(),
    pinata_look.requirements(),
    bind_creature.requirements(),
    rotation_essence_reward.requirements(),
    path_gain.requirements(),
    path_mission.requirements(),
    path_window.requirements(),
    mail.requirements(),
    commodity.requirements(),
    auction.requirements(),
    challenge.requirements(),
    flight_purchase.requirements(),
    founding.requirements(),
    guild_banner.requirements(),
    guild_bank.requirements(),
    rapid_transport.requirements(),
    sent_words.requirements(),
    rune_cost.requirements(),
    rune_fit.requirements(),
    rune_effects.requirements(),
    circuit.requirements(),
    talent_bonus.requirements(),
    costume.requirements(),
    duel.requirements(),
    dye.requirements(),
    stylist.requirements(),
  ])
}
