//// What the character copies to the unit and the unit applies: the kinds of copy, what each
//// holds and the revision of each kind. Pure vocabulary that both processes read; the messages
//// that carry it are genesis_prime/unit/message (`Copy`) and genesis_prime/character/message
//// (`Applied`).
////
//// - **A copy is the character's value of something the unit reads**, with a revision of its
////   own kind that the character counts up. The unit applies a copy only above the revision it
////   holds (genesis_prime/unit/player/copies).
//// - **The player's level is no copy of its own:** the unit's stat 10 holds it, and
////   `LevelKind` only numbers the changes. The player's race and faction never change in a
////   play and are made into the unit at its start.
//// - **`PathKind` carries the player's path** (Prerequisite type 52, which gates spells and
////   creatures' visibility): the unit reads it for the spell gate (`prerequisite_player.of`) and
////   for the hidden set (`visibility_check.checked`). It is a kind of its own, held in
////   `Copies.path`, because the path changes in a play (the path window) while `Identity` is
////   constant, and the unit writes no frame for it: the client was told in the character's own
////   frames.
//// - **`TitleKind` carries the title the player shows** (the character window's pick, 0x78E):
////   the unit holds it as `state.unit.title_id`, writes 0x189 for its own unit and tells its
////   viewers, and a viewer that comes later is created with it in the 0x262.
//// - **`BodyKind` carries the body a stylist changed**, its visuals and its bone values: the unit
////   lays the gear it holds over the body, writes what changed of both to its own client and
////   tells its viewers, and a viewer that comes later is created with it. A unit made later is
////   built from the character's row, which holds it.
//// - **`GuildKind` carries the guild the nameplate shows**, which the unit holds, writes and
////   relays as it does the title. A new unit starts with none, so the character copies it again.
//// - **`GroupKind` carries the group the player is in**, which the unit holds in
////   `state.unit.group_id`, writes 0x936 for its own unit and tells its viewers and the map. A new
////   unit starts with it (`UnitStart.group_id`, and the revision of its copy).
//// - **`QuestsKind` carries the quest view and the spell buttons the client holds** (7a2): what
////   the unit reads of the log (`state.quests_of`, the departures a use opens) and the spells a
////   press may cast for an open objective (`cast.shortcut`).
//// - **`ItemsKind` carries the held items and the recipes the character holds, and `GearKind` what
////   the worn items give**: the unit reads the items to find the item a press names and to
////   check a prerequisite, the recipes to refuse a recipe item that teaches nothing new, and the gear
////   for the weapon, the properties, the look and the standing spells. A level that changes
////   what the worn items give is a `GearKind` copy after the `LevelKind` copy.
//// - **`AchievementsKind` carries the achievement entries the client holds** that a step changed:
////   the unit reads them (`state.copies.achievements`) for a prerequisite of type 7 or 201, on a
////   creature's gates and visibility and on a cast's gates. A new unit starts with them all
////   (`UnitStart.achievements`).
//// - **An items copy names the last `Spend` the character answered** (`answered`, the `ref` the
////   unit numbered it by, applied or refused): the unit applies the spends it holds above that
////   `ref` on top of the copy's items, so a copy that crosses a press never gives the charge
////   back (genesis_prime/unit/player/copies).

import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/table/id.{type EldanAugmentationId, type Spell4BaseId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/worn_gear.{type Gear}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/ability_book
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// The kinds of copy.
pub type Kind {
  BarsKind
  LevelKind
  QuestsKind
  ItemsKind
  GearKind
  PathKind
  TitleKind
  BodyKind
  GuildKind
  TradeskillsKind
  GroupKind
  AchievementsKind
  PvpFlagKind
}

/// What one copy holds.
pub type Change {
  /// The bars the unit reads, whole.
  BarsChanged(bars: Bars)
  /// The quest view and the buttons the unit reads, whole.
  QuestsChanged(quests: Quests)
  /// The items the player holds, whole, and the `ref` of the last `Spend` the character has
  /// answered, whether it saved it or refused it (0 before the first), and the
  /// TradeskillSchematic2 ids of the recipes the character holds, which a use of a recipe item
  /// reads (the unit refuses an item that teaches nothing new), and the GenericUnlockEntry ids
  /// the account holds, which a prerequisite of type 245 reads (an unlocked dye). `collected`
  /// are the mounts the character holds, which a press casts and a prerequisite of type 214
  /// reads. `offered` are
  /// the guids offered in the open trade, which no use takes.
  ItemsChanged(
    items: List(HeldItem),
    answered: Int,
    schematics: Set(Int),
    generic_unlocks: Set(Int),
    looks: Set(Int),
    collected: List(ability_book.Collected),
    offered: Set(Int),
  )
  /// What the worn items give, whole: the unit writes the look and the properties that follow
  /// it, then the standing spells.
  GearChanged(gear: Gear)
  /// The player's path (0 to 3: Soldier, Settler, Scientist, Explorer) after a change in the
  /// path window, whole: the unit holds it and writes nothing; the character has written the
  /// client's frames of the change.
  PathChanged(path: Int)
  /// The title the player shows (a CharacterTitle id, 0 for none) after a pick in the
  /// character window, whole: the unit writes 0x189 for its own unit to the player's client,
  /// holds the title as `state.unit.title_id`, which its 0x262 for a later viewer carries, and
  /// tells its viewers `unit_news.TitleChanged`.
  TitleChanged(title_id: Int)
  /// The player's body after a new look bought at a stylist, whole: the body visuals of the look
  /// (no worn item's) and the bone values.
  BodyChanged(visuals: List(ItemVisual), bones: List(Int))
  /// The guild or circle the player's nameplate shows and the ids of all it is in, `None` for
  /// none: the unit writes 0x4ae and 0x4d4
  /// for its own unit to the player's client, holds both on the record its 0x262 for a later
  /// viewer carries, and tells its viewers `unit_news.GuildChanged`.
  GuildChanged(nameplate: Option(Nameplate), holomark: Option(Holomark))
  /// The group the player is in (0 for none) after the groups service says so.
  GroupChanged(group_id: Int)
  /// The player's PvP flags (`opcode.0x8bd`) after they change: the unit holds them as
  /// `state.unit.pvp_flags`, writes 0x8bd for its own unit and tells its viewers
  /// `unit_news.PvpFlags`.
  PvpFlagChanged(pvp_flags: Int)
  /// The tier the client measures for each active tradeskill of the player, by tradeskill id,
  /// whole: what a prerequisite of type 19 reads and what a gather needs. The unit writes
  /// nothing.
  TradeskillsChanged(tiers: Dict(Int, Int))
  /// The achievement entries of the client's manager that changed, each with its whole new
  /// words: what a prerequisite of type 7 or 201 reads. The unit starts with them all
  /// (`UnitStart.achievements`), and writes nothing.
  AchievementsChanged(entries: List(AchievementEntry))
  /// The player reached `level`: the unit sets stat 10 and its properties, writes 0x938, then
  /// `after_stat` (the points 0x169, the abilities 0x111 and 0x1a0, and the frames the kill that
  /// rose the level made for its objectives, which must follow 0x938: part 0 row C), tells its
  /// viewers the news of the level, and then writes the bases of `gear` at the level (0x93a and
  /// the viewers' news of them). The gear is what the worn items give at the level, held from
  /// then at `gear_revision`; the unit writes none of its look or standing spells.
  LevelChanged(
    level: Int,
    gear: Gear,
    gear_revision: Int,
    after_stat: List(Frame),
  )
}

/// What the unit draws the guild's holomark from: the guild's banner and the player's choice
/// of the marks.
pub type Holomark {
  Holomark(banner: GuildStandard, choice: store.HolomarkChoice)
}

/// What a player's unit shows of its guild and circles: the name and type of the one its
/// nameplate shows, and the ids of all of them.
pub type Nameplate {
  Nameplate(name: String, guild_type: Int, guild_ids: List(Int))
}

/// The tiers above 1, the AMPs and the bar the player holds in the active set: what a press reads
/// (`held_plans_of`, the bar of a type 221 check) and what the standing spells follow (`amp_wanted`).
/// The other sets are the character's; no rule of the unit reads them.
pub type Bars {
  Bars(
    held_tiers: List(#(Spell4BaseId, Int)),
    held_amps: List(EldanAugmentationId),
    /// The twelve slots of the active set, slot 0 first, an empty slot `None`: what a prerequisite
    /// of type 221 reads (genesis_prime/shared/quest/prerequisite `Checker.bar`).
    bar: List(Option(Spell4BaseId)),
    /// The action sets the player has open, set 0 among them, in number order: what a
    /// prerequisite of type 239 reads (genesis_prime/shared/quest/prerequisite `Player`).
    open_sets: List(Int),
  )
}

/// What the unit reads of the quest log: the view (`quest_log.view`) and the Spell4 ids of the
/// buttons the client holds for the log's open cast objectives (`objective.buttons`; the unit
/// reads the spell ids only).
pub type Quests {
  Quests(view: QuestView, held_buttons: Set(Int))
}

/// The last revision of each kind: what the character has sent, or what the unit holds. A
/// unit is made with the character's, so a copy sent to a unit that left leaves no barrier
/// waiting on the next one.
pub type Revisions {
  Revisions(
    bars: Int,
    level: Int,
    quests: Int,
    items: Int,
    gear: Int,
    path: Int,
    title: Int,
    body: Int,
    guild: Int,
    tradeskills: Int,
    group: Int,
    achievements: Int,
    pvp_flag: Int,
  )
}

/// The revision held or sent of `kind`.
pub fn revision_of(revisions revisions: Revisions, kind kind: Kind) -> Int {
  case kind {
    BarsKind -> revisions.bars
    LevelKind -> revisions.level
    QuestsKind -> revisions.quests
    ItemsKind -> revisions.items
    GearKind -> revisions.gear
    PathKind -> revisions.path
    TitleKind -> revisions.title
    BodyKind -> revisions.body
    GuildKind -> revisions.guild
    TradeskillsKind -> revisions.tradeskills
    GroupKind -> revisions.group
    AchievementsKind -> revisions.achievements
    PvpFlagKind -> revisions.pvp_flag
  }
}

/// `revisions` with the revision of `kind` set.
pub fn with_revision(
  revisions revisions: Revisions,
  kind kind: Kind,
  revision revision: Int,
) -> Revisions {
  case kind {
    BarsKind -> Revisions(..revisions, bars: revision)
    LevelKind -> Revisions(..revisions, level: revision)
    QuestsKind -> Revisions(..revisions, quests: revision)
    ItemsKind -> Revisions(..revisions, items: revision)
    GearKind -> Revisions(..revisions, gear: revision)
    PathKind -> Revisions(..revisions, path: revision)
    TitleKind -> Revisions(..revisions, title: revision)
    BodyKind -> Revisions(..revisions, body: revision)
    GuildKind -> Revisions(..revisions, guild: revision)
    TradeskillsKind -> Revisions(..revisions, tradeskills: revision)
    GroupKind -> Revisions(..revisions, group: revision)
    AchievementsKind -> Revisions(..revisions, achievements: revision)
    PvpFlagKind -> Revisions(..revisions, pvp_flag: revision)
  }
}

/// The kind a change is of.
pub fn kind_of(change change: Change) -> Kind {
  case change {
    BarsChanged(..) -> BarsKind
    LevelChanged(..) -> LevelKind
    QuestsChanged(..) -> QuestsKind
    ItemsChanged(..) -> ItemsKind
    GearChanged(..) -> GearKind
    PathChanged(..) -> PathKind
    TitleChanged(..) -> TitleKind
    BodyChanged(..) -> BodyKind
    GuildChanged(..) -> GuildKind
    TradeskillsChanged(..) -> TradeskillsKind
    GroupChanged(..) -> GroupKind
    AchievementsChanged(..) -> AchievementsKind
    PvpFlagChanged(..) -> PvpFlagKind
  }
}
