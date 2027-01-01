//// A go's heal rows told to the player that is its primary target
//// (`genesis_prime/unit/spell/strike`), run as the pure rule it is on a driven clock: which go
//// selects a player, the tell its connection is sent, and the answer that fills the
//// player's place in the round. Expected values come from these places.
//// - The client's rows, kept in the fixture (`table_rows -- Spell4Effects 62019`,
////   `-- Spell4 32820 32893`): Mind Over Body (Spell4 32820) holds one heal, Spell4Effects
////   62019 (type 10, targetFlags 2 = the primary target, no tickTime, no delay, parameter
////   13 x 0.3281 and 10 x 17.51); Telekinetic Strike (Spell4 32893) holds none.
//// - The caster of level 5 and 400 Support Rating gives that row round(0.3281 x 100) +
////   17.51 x 5 = 33 + 87.55 = 121 (the stat part is rounded alone, `0x140565600`; the
////   doc of `healing_caster` in `test/shared/spell/cast_heal_test.gleam`).
//// - The strike rule's own doc comment and `strike_tell`'s: a strike is told once for each
////   place; a round closes when each place is filled or its 1 s deadline is processed; the
////   go lists the units in selection order; an answer for a round that is closed or a
////   place that is filled is dropped.

import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id, UnitProperty2Id}
import genesis_prime/platform/step/step.{Now}
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/heal_parts.{Split}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell.{
  type PlayerAnswered, type PlayerOutcome, HealLanded, HealsLanded,
  PlayerAnswered, PlayerDead,
}
import genesis_prime/shared/creature/creature_combat.{Attackable}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/state.{GoAsked} as cast_state
import genesis_prime/unit/sight/player_address.{
  type PlayerAddress, PlayerAddress,
}
import genesis_prime/unit/sight/player_state
import genesis_prime/unit/sight/shown
import genesis_prime/unit/spell/shortcut_spell
import genesis_prime/unit/spell/strike.{
  type Attacker, type Effect, type Selection, Selection,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import shared/combat/rating_support
import support/attacker_support
import support/client_tables
import support/fixture_tables
import support/place_support
import support/planted_table
import support/player_state_support
import support/properties_support
import support/spell_tables
import support/whole_data
import tools/owned_test
import unit/cast/cast_support
import unit/spell/strike_support
import unitest

const mind_over_body = 32_820

const telekinetic_strike = 32_893

/// The player the map named: connection 3, in the stay its notice named.
fn ally(unit_id unit_id: Int) -> PlayerAddress {
  PlayerAddress(address: map_support.address(number: 3), unit_id:)
}

/// The areas of the fixture's rows with the area of Mind Over Body: the fixture's plans
/// hold the level-1 trees only, so Mind Over Body (an Esper's at level 6) is planned on its
/// own, in an area of no row, as the load builds a spell with no `Spell4AoeTargetConstraints`
/// row.
fn areas() -> spell_area.Areas {
  dict.insert(
    spell_tables.fixture_areas(),
    mind_over_body,
    spell_tables.area_alone(spell4_id: mind_over_body),
  )
}

fn area_of(spell4_id spell4_id: Int) -> spell_area.SpellArea {
  let assert Ok(area) =
    spell_area.of_spell(areas: areas(), spell4_id: Spell4Id(spell4_id))
    as "the spell is in the areas"
  area
}

/// The instant heal rows Mind Over Body's first phase tells a player.
fn mind_over_body_heals() -> List(spell_area.GoHeal) {
  let assert Ok(phase) =
    spell_area.phase(
      spell: area_of(spell4_id: mind_over_body),
      phase: 0,
      spent: None,
    )
    as "Mind Over Body has a first phase"
  phase.heals
}

fn go(
  primary_target primary_target: Int,
  spell4_id spell4_id: Int,
) -> cast_state.GoAsked {
  GoAsked(
    cast_id: 5,
    phase: 0,
    spell4_id: Spell4Id(spell4_id),
    primary_target:,
    spent: None,
    started_at: strike_support.start_pose(),
    fired: False,
  )
}

fn at(ms ms: Int) -> step.Now {
  Now(monotonic_ms: ms, filetime: 0)
}

/// The caster of level 5 and 400 Support Rating, with the healing multiplier outgoing 162
/// at 1.25 and `sight` its players in sight by unit id.
fn healer(sight sight: List(PlayerAddress)) -> Attacker {
  healer_with(sight:, support_rating: 400.0, outgoing: 1.25)
}

/// The same with this Support Rating and this healing multiplier outgoing.
fn healer_with(
  sight sight: List(PlayerAddress),
  support_rating support_rating: Float,
  outgoing outgoing: Float,
) -> Attacker {
  let properties =
    properties_support.with_modifier(
      properties: properties_support.fresh(level: 1),
      source: cast_support.source_of(cast_id: 162, effect_id: 1900),
      modifier: unit_properties.Change(
        property: UnitProperty2Id(162),
        mode: 1,
        multiplier: outgoing,
        flat: 0.0,
        per_level: 0.0,
      ),
    )
  strike.Attacker(
    ..strike_support.attacker(),
    stats: damage.Attacker(
      ..attacker_support.fresh(),
      level: 5,
      assault_rating: 0.0,
      support_rating:,
    ),
    properties:,
    players_in_sight: dict.from_list(
      list.map(sight, fn(address) { #(address.unit_id, address) }),
    ),
  )
}

fn selected(
  primary_target primary_target: Int,
  spell4_id spell4_id: Int,
  sight sight: List(PlayerAddress),
  picture picture: shown.Picture,
) -> Selection {
  strike.select(
    asked: go(primary_target:, spell4_id:),
    attacker: healer(sight:),
    picture:,
    areas: areas(),
    now_ms: 1000,
  )
}

/// A picture of the player 9 and the creature 20, both shown.
fn picture() -> shown.Picture {
  dict.from_list([
    #(9, shown.ShownPlayer(state: player_state_support.a_player())),
    #(
      20,
      strike_support.creature_at(
        x: 0.0,
        z: -3.0,
        alive: True,
        attackable: Attackable(exile: True, dominion: True),
      ),
    ),
  ])
}

type SelectRow {
  SelectRow(
    reason: String,
    primary_target: Int,
    spell4_id: Int,
    sight: List(PlayerAddress),
    players: List(PlayerAddress),
    heals: List(Int),
  )
}

pub fn a_go_selects_a_player_primary_target_only_when_it_is_in_sight_and_the_phase_has_heal_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      SelectRow(
        "the primary target is a player in sight and Mind Over Body has the heal row 62019: the player and the row are selected",
        9,
        mind_over_body,
        [ally(unit_id: 9)],
        [ally(unit_id: 9)],
        [62_019],
      ),
      SelectRow(
        "the primary target is a creature the picture shows: no player, no row",
        20,
        mind_over_body,
        [ally(unit_id: 9)],
        [],
        [],
      ),
      SelectRow(
        "the primary target is the caster itself, which is no player in its own sight",
        7,
        mind_over_body,
        [ally(unit_id: 9)],
        [],
        [],
      ),
      SelectRow(
        "the player left the caster's sight between the press and the go: no player, no row",
        9,
        mind_over_body,
        [],
        [],
        [],
      ),
      SelectRow(
        "Telekinetic Strike holds no heal row: the player in sight is not selected",
        9,
        telekinetic_strike,
        [ally(unit_id: 9)],
        [],
        [],
      ),
    ],
    fn(row) {
      let selection =
        selected(
          primary_target: row.primary_target,
          spell4_id: row.spell4_id,
          sight: row.sight,
          picture: picture(),
        )
      assert selection.players == row.players as row.reason
      assert list.map(selection.heals, fn(heal) { heal.effect_id.value })
        == row.heals
        as row.reason
      assert selection.units == []
        as "a player is not among the creatures a strike is told to, and no creature is added for a heal"
    },
  )
}

/// Outside a duel an attack puts nothing on a player who is no ally: a heal row aimed at the
/// primary target is told to a friend and to a member of the caster's group, and to no other
/// player of the other faction.
pub fn a_heal_is_told_to_no_primary_target_who_is_no_ally_test() -> Nil {
  use <- owned_test.run(60_000)
  let enemy =
    player_state.PlayerState(
      ..player_state_support.a_player(),
      disposition: faction_level.Hostile,
      pvp_flagged: True,
    )
  list.each(
    [
      #("an enemy", enemy, 0, []),
      #(
        "a group member of the other faction",
        player_state.PlayerState(..enemy, group_id: 5),
        5,
        [ally(unit_id: 9)],
      ),
      #("a friend", player_state_support.a_player(), 0, [ally(unit_id: 9)]),
    ],
    fn(row) {
      let #(why, state, group_id, players) = row
      let selection =
        strike.select(
          asked: go(primary_target: 9, spell4_id: mind_over_body),
          attacker: strike.Attacker(
            ..healer(sight: [ally(unit_id: 9)]),
            group_id:,
          ),
          picture: dict.from_list([#(9, shown.ShownPlayer(state:))]),
          areas: areas(),
          now_ms: 1000,
        )
      assert selection.players == players as why
    },
  )
}

// ---- the allies of a friendly area ----

/// A player of the picture at (`x`, `z`) in the caster's world and zone, Friendly to it, whom a
/// caster at the origin facing -z has `z` metres behind it when `z` is positive.
fn player_at(x x: Float, z z: Float) -> shown.Shown {
  shown.ShownPlayer(
    state: player_state.PlayerState(
      ..player_state_support.a_player(),
      place: Some(place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x:,
        y: 0.0,
        z:,
      )),
    ),
  )
}

/// A player of the picture at (`x`, `z`) as `player_at` has it, missing `missing` health of
/// the maximum `player_state_support.full_health`.
fn hurt_at(x x: Float, z z: Float, missing missing: Int) -> shown.Shown {
  let assert shown.ShownPlayer(state:) = player_at(x:, z:)
    as "`player_at` is a shown player"
  shown.ShownPlayer(
    state: player_state.PlayerState(
      ..state,
      health: player_state_support.full_health - missing,
    ),
  )
}

/// The areas of the fixture's rows with Emission's heal row 141384 aimed at the area alone
/// (targetFlags 4, as Dual Fire's rows 84876 and 126516 are) and its area row 662 ordered by
/// missing health (targetSelection 5) taking `count` units, built as the load builds them.
fn emission_by_health_at_the_area_alone(count count: Int) -> spell_area.Areas {
  emission_by_health(flags: 4, count:, min_range: 0.0)
}

/// The areas of the fixture's rows with Emission's heal row 141384 of the targetFlags `flags`
/// and its area row 662 ordered by missing health (targetSelection 5), taking `count` units
/// from `min_range` metres, built as the load builds them.
fn emission_by_health(
  flags flags: Int,
  count count: Int,
  min_range min_range: Float,
) -> spell_area.Areas {
  emission_by_health_edited(flags:, count:, min_range:, telegraph: [])
}

/// The same with Emission's hit row (TelegraphDamage 3063, a cone drawn on the caster) made a
/// circle of 15 m with no offset drawn on the cast's target, as Warden's and Barrier's children
/// hold theirs: a spell that centres its area on the unit it is cast on and reads no facing, so
/// the load builds it for a child started on an ally (`spell_area.start_placed`).
fn emission_by_health_on_its_target(
  flags flags: Int,
  count count: Int,
  min_range min_range: Float,
) -> spell_area.Areas {
  emission_by_health_edited(flags:, count:, min_range:, telegraph: [
    #("TelegraphDamage", 3063, [
      #("damageShapeEnum", planted_table.Integer(0)),
      #("param00", planted_table.Float(15.0)),
      #("param01", planted_table.Float(0.0)),
      #("param02", planted_table.Float(0.0)),
      #("targetTypeFlags", planted_table.Integer(0)),
    ]),
  ])
}

fn emission_by_health_edited(
  flags flags: Int,
  count count: Int,
  min_range min_range: Float,
  telegraph telegraph: List(#(String, Int, List(#(String, planted_table.Cell)))),
) -> spell_area.Areas {
  fixture_tables.changes(
    edits: [
      #("Spell4Effects", 141_384, [
        #("targetFlags", planted_table.Integer(flags)),
      ]),
      #("Spell4AoeTargetConstraints", 662, [
        #("targetSelection", planted_table.Integer(5)),
        #("targetCount", planted_table.Integer(count)),
        #("minRange", planted_table.Float(min_range)),
      ]),
      ..telegraph
    ],
    body: fn(tables) {
      let assert Ok(areas) = spell_area.build(tables:)
        as "the edited rows build their areas"
      areas
    },
  )
}

/// The fixture's areas with the row of Emission's area (58841: Spell4AoeTargetConstraints 662,
/// 0 to 15 m, 4 targets, Closest) taking `count` units in `order`.
fn emission_areas(
  order order: area.Order,
  count count: Int,
) -> spell_area.Areas {
  emission_ordered(areas: spell_tables.fixture_areas(), order:, count:)
}

/// `areas` with Emission's area row taking `count` units in `order`.
fn emission_ordered(
  areas areas: spell_area.Areas,
  order order: area.Order,
  count count: Int,
) -> spell_area.Areas {
  let assert Ok(emission) = dict.get(areas, 58_841)
    as "Emission is in the fixture's areas"
  let assert Some(row) = emission.row as "Emission has an area row"
  dict.insert(
    areas,
    58_841,
    spell_area.SpellArea(
      ..emission,
      row: Some(area.Row(..row, order:, target_count: count)),
    ),
  )
}

/// The fixture's areas with Emission's rows (Spell4 58841: its heal row 141384 of targetFlags 5
/// and its area row 662 ordered Closest) made to start Mental Boon's child 33258 on each unit its
/// area selects: the heal row itself turned into a Proxy at the area alone, or, with `heal_too`,
/// the heal row kept and a copy of it turned into that Proxy (row 900501). The area takes `count`
/// units. Emission's channel is cut to one pulse (channelMaxTime equal to channelInitialDelay),
/// so that the Proxy fires once. The edits stand in for no client row; they are the shape of Sentinel 54395 (a Proxy and no
/// heal) and of a phase that holds both.
fn emission_proxying(
  heal_too heal_too: Bool,
  count count: Int,
) -> spell_area.Areas {
  let as_proxy = [
    #("effectType", planted_table.Integer(26)),
    #("targetFlags", planted_table.Integer(4)),
    #("dataBits00", planted_table.Integer(33_258)),
  ]
  let assert Ok(rows) = case heal_too {
    True ->
      fixture_tables.add(
        rows: fixture_tables.rows(),
        table: "Spell4Effects",
        copy_of: 141_384,
        id: 900_501,
        with: as_proxy,
      )
    False -> Ok(fixture_tables.rows())
  }
    as "the heal row 141384 is in the fixture"
  let assert Ok(rows) =
    fixture_tables.change_all(rows:, edits: [
      #("Spell4", 58_841, [#("channelMaxTime", planted_table.Integer(410))]),
      #("Spell4AoeTargetConstraints", 662, [
        #("targetCount", planted_table.Integer(count)),
      ]),
      ..case heal_too {
        True -> []
        False -> [#("Spell4Effects", 141_384, as_proxy)]
      }
    ])
    as "the edits name rows and columns the fixture holds"
  fixture_tables.on_rows(rows:, reaching: [], body: fn(tables) {
    let assert Ok(areas) = spell_area.build(tables:)
      as "the edited rows build their areas"
    areas
  })
}

/// The fixture's areas with Emission's heal row 141384 made a UnitPropertyModifier of the units
/// its area selects (the cells of Energy Auger's row 217926: property 100, 5000 ms, targetFlags
/// 4), so the phase holds that change and no heal or Proxy, and its area row 662 taking `count`
/// units. The edits stand in for no client row; they are the shape of Energy Auger's phase in
/// the area of a spell that finds allies.
fn emission_changing(count count: Int) -> spell_area.Areas {
  fixture_tables.changes(
    edits: [
      #("Spell4Effects", 141_384, fixture_tables.area_modifier_cells()),
      #("Spell4AoeTargetConstraints", 662, [
        #("targetCount", planted_table.Integer(count)),
      ]),
    ],
    body: fn(tables) {
      let assert Ok(areas) = spell_area.build(tables:)
        as "the edited rows build their areas"
      areas
    },
  )
}

/// `areas` with Emission's area made to take the caster's party only (bit 16).
fn party_only(areas: spell_area.Areas) -> spell_area.Areas {
  let assert Ok(emission) = dict.get(areas, 58_841)
    as "Emission is in the areas"
  dict.insert(
    areas,
    58_841,
    spell_area.SpellArea(
      ..emission,
      spell: spell_plan.Spell(
        ..emission.spell,
        targeting: target_mechanic.Targeting(
          ..emission.spell.targeting,
          valid_targets: target_mechanic.valid_same_group_only,
        ),
      ),
    ),
  )
}

/// `areas` with Emission's target mechanic counting its caster (flags bit 0x20,
/// `target_mechanic.counts_caster`), which its own row does not: the shape of Triage and of Voidspring's field.
fn counting_the_caster(areas: spell_area.Areas) -> spell_area.Areas {
  let assert Ok(emission) = dict.get(areas, 58_841)
    as "Emission is in the areas"
  dict.insert(
    areas,
    58_841,
    spell_area.SpellArea(
      ..emission,
      spell: spell_plan.Spell(
        ..emission.spell,
        targeting: target_mechanic.Targeting(
          ..emission.spell.targeting,
          mechanics_flags: int.bitwise_or(
            emission.spell.targeting.mechanics_flags,
            0x20,
          ),
        ),
      ),
    ),
  )
}

/// The fixture's areas with Emission's heal row 141384 made a Proc held by the units its area
/// selects (the cells of Healing Salve's row 86457, `fixture_tables.area_proc_cells`), so the
/// phase holds that Proc and no heal, Proxy or change, and its area row 662 taking `count` units.
/// The edits stand in for no client row; they are the shape of Healing Salve's phase in the area
/// of a spell that finds allies.
fn emission_procing(count count: Int) -> spell_area.Areas {
  fixture_tables.changes(
    edits: [
      #("Spell4Effects", 141_384, fixture_tables.area_proc_cells()),
      #("Spell4AoeTargetConstraints", 662, [
        #("targetCount", planted_table.Integer(count)),
      ]),
    ],
    body: fn(tables) {
      let assert Ok(areas) = spell_area.build(tables:)
        as "the edited rows build their areas"
      areas
    },
  )
}

type AllyRow {
  AllyRow(
    reason: String,
    areas: spell_area.Areas,
    picture: List(#(Int, shown.Shown)),
    sight: List(Int),
    players: List(Int),
  )
}

/// A friendly area selects the allies inside it (`Spell4AoeTargetConstraints.targetSelection`
/// and `.targetCount`; the client selects none itself, `Spell4AoeTargetConstraints.client_use`,
/// and its texts 361096 and 508644 say "yourself and N allies"): Emission's cone 3063 (shape 8,
/// 1 to 15 m over 50 degrees, ahead of the caster) capped by its row, nearest or furthest first,
/// from the players the caster has an address for, and never a creature or the caster. A foe's
/// area (Kick's) selects no player.
pub fn a_friendly_area_selects_the_allies_inside_it_by_its_order_and_count_and_a_hostile_one_selects_no_player_test() -> Nil {
  use <- owned_test.run(60_000)
  let three = [
    #(31, player_at(x: 0.0, z: -10.0)),
    #(32, player_at(x: 0.0, z: -4.0)),
    #(33, player_at(x: 0.0, z: -7.0)),
  ]
  list.each(
    [
      AllyRow(
        "three allies inside, count 2, nearest first: the two nearest, in order of distance",
        emission_areas(order: area.Nearest, count: 2),
        three,
        [31, 32, 33],
        [32, 33],
      ),
      AllyRow(
        "the same, furthest first: the two furthest, furthest first",
        emission_areas(order: area.Furthest, count: 2),
        three,
        [31, 32, 33],
        [31, 33],
      ),
      AllyRow(
        "an ally 40 m away and one 6 m behind the caster, outside the cone, are not selected",
        emission_areas(order: area.Nearest, count: 4),
        [
          #(32, player_at(x: 0.0, z: -4.0)),
          #(34, player_at(x: 0.0, z: -40.0)),
          #(35, player_at(x: 0.0, z: 6.0)),
        ],
        [32, 34, 35],
        [32],
      ),
      AllyRow(
        "the nearest ally has no address in the caster's sight: there is nothing to tell it, so the count of 1 goes to the next",
        emission_areas(order: area.Nearest, count: 1),
        [
          #(32, player_at(x: 0.0, z: -4.0)),
          #(36, player_at(x: 0.0, z: -3.0)),
        ],
        [32],
        [32],
      ),
      AllyRow(
        "a creature inside the cone is not selected, and the caster, shown as a player, is never one of the units of its area",
        emission_areas(order: area.Nearest, count: 4),
        [
          #(7, player_at(x: 0.0, z: -2.0)),
          #(
            20,
            strike_support.creature_at(
              x: 0.0,
              z: -5.0,
              alive: True,
              attackable: Attackable(exile: True, dominion: True),
            ),
          ),
          #(32, player_at(x: 0.0, z: -4.0)),
        ],
        [7, 32],
        [32],
      ),
      AllyRow(
        "by missing health, count 2: the two others missing the most, the most first, and the caster, missing more than any, is not among them (its flag heals it)",
        emission_areas(order: area.MissingMostHealth, count: 2),
        [
          #(7, hurt_at(x: 0.0, z: 0.0, missing: 4000)),
          #(31, hurt_at(x: 0.0, z: -10.0, missing: 100)),
          #(32, hurt_at(x: 0.0, z: -4.0, missing: 900)),
          #(33, hurt_at(x: 0.0, z: -7.0, missing: 500)),
          #(34, hurt_at(x: 0.0, z: -5.0, missing: 0)),
        ],
        [7, 31, 32, 33, 34],
        [32, 33],
      ),
      AllyRow(
        "by missing health, fewer allies than the count: all of them, the unhurt one last",
        emission_areas(order: area.MissingMostHealth, count: 4),
        [
          #(31, hurt_at(x: 0.0, z: -4.0, missing: 0)),
          #(32, hurt_at(x: 0.0, z: -10.0, missing: 300)),
        ],
        [31, 32],
        [32, 31],
      ),
      AllyRow(
        "by missing health, an ally outside the cone is not selected whatever it misses",
        emission_areas(order: area.MissingMostHealth, count: 4),
        [
          #(32, hurt_at(x: 0.0, z: -4.0, missing: 10)),
          #(34, hurt_at(x: 0.0, z: -40.0, missing: 4999)),
          #(35, hurt_at(x: 0.0, z: 6.0, missing: 4999)),
        ],
        [32, 34, 35],
        [32],
      ),
      AllyRow(
        "a heal row aimed at the area alone (targetFlags 4, as Dual Fire's) by missing health, count 2: the two allies missing the most, the most first (the caster's own place among the candidates is the next test's)",
        emission_by_health_at_the_area_alone(count: 2),
        [
          #(32, hurt_at(x: 0.0, z: -4.0, missing: 4000)),
          #(33, hurt_at(x: 0.0, z: -7.0, missing: 4800)),
          #(34, hurt_at(x: 0.0, z: -9.0, missing: 100)),
        ],
        [32, 33, 34],
        [33, 32],
      ),
    ],
    fn(row) {
      let selection =
        strike.select(
          asked: go(primary_target: 7, spell4_id: 58_841),
          attacker: healer(
            sight: list.map(row.sight, fn(unit_id) { ally(unit_id:) }),
          ),
          picture: dict.from_list(row.picture),
          areas: row.areas,
          now_ms: 1000,
        )
      assert list.map(selection.players, fn(address) { address.unit_id })
        == row.players
        as row.reason
      assert selection.units == []
        as "no creature is selected by a friendly area, and a player is no creature a strike is told to"
    },
  )
  // A phase that starts a child on each ally it selects (a Proxy at the area, the shape of
  // Sentinel's and Affinity's rows) selects the allies in the area's order, from the players
  // the caster has an address for, and answers each at once as a hit: no tell, no roll, no
  // seed byte. A heal row beside it tells the allies that pass its gate and the Proxy hits
  // the rest.
  let beside = dict.from_list(three)
  let proxied_by = fn(areas, sight) {
    let attacker =
      healer(sight: list.map(sight, fn(unit_id) { ally(unit_id:) }))
    let selection =
      strike.select(
        asked: go(primary_target: 7, spell4_id: 58_841),
        attacker:,
        picture: beside,
        areas:,
        now_ms: 1000,
      )
    #(attacker, selection)
  }
  let only_proxy = emission_proxying(heal_too: False, count: 2)
  let #(attacker, selection) = proxied_by(only_proxy, [31, 32, 33])
  assert list.map(selection.players, fn(address) { address.unit_id })
    == [32, 33]
    as "a Proxy at the area and no heal row: the two nearest allies, in the area's order"
  assert selection.acts_on_each_unit && selection.heals == []
    as "the phase starts children and tells no heal"
  assert strike.entropy_needed(
      selection:,
      caster: strike_support.caster_unit_id,
    )
    == 0
    as "an ally selected for a Proxy takes no seed byte"
  let #(opened, effects) =
    strike.begin(
      strike: strike.new(),
      selection:,
      attacker:,
      formulas: rating_support.formulas(),
      entropy: <<>>,
      gate: strike_support.passes_all(),
      now: at(ms: 1000),
    )
  assert strike_support.players_told(effects:) == []
    && strike_support.creatures_told(effects:) == []
    as "no ally is told anything for the selection"
  let assert [#(_, struck, _)] = strike_support.rounds_closed(effects:)
    as "the round has nothing to wait for and closes at once"
  assert struck
    == [hit_of(unit_id: 32, heals: []), hit_of(unit_id: 33, heals: [])]
    as "each ally is answered as a hit with no heal landed, in the area's order"
  assert opened == strike.new() as "no round stays open"
  let #(_, selection) = proxied_by(only_proxy, [31, 33])
  assert list.map(selection.players, fn(address) { address.unit_id })
    == [33, 31]
    as "the nearest ally has no address in the caster's sight: it is out, and the count goes to the next"
  let #(attacker, selection) =
    proxied_by(emission_proxying(heal_too: True, count: 2), [32, 33])
  let refuses_33 = fn(_, side, _, rolls) {
    case side {
      cast_state.UnitSide(unit_id: 33) -> #(cast_state.GateFails, rolls)
      cast_state.UnitSide(..) | cast_state.CasterSide -> #(
        cast_state.Starts,
        rolls,
      )
    }
  }
  let #(state, effects) =
    strike.begin(
      strike: strike.new(),
      selection:,
      attacker:,
      formulas: rating_support.formulas(),
      entropy: strike_support.seed_for(selection:),
      gate: refuses_33,
      now: at(ms: 1000),
    )
  assert list.map(strike_support.players_told(effects:), fn(told) {
      { told.0 }.unit_id
    })
    == [32]
    as "the heal is told to the ally that passes its gate alone"
  let #(_, effects) =
    strike.player_answered(
      strike: state,
      answer: PlayerAnswered(
        key: strike_tell.Key(
          cast_id: 5,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id: 32,
        ),
        outcome: HealsLanded(heals: [first_heal()]),
      ),
      now: at(ms: 1001),
    )
  let assert [#(_, struck, _)] = strike_support.rounds_closed(effects:)
    as "the ally's answer closes the round"
  assert struck
    == [
      hit_of(unit_id: 32, heals: [first_heal()]),
      hit_of(unit_id: 33, heals: []),
    ]
    as "the ally the heal's gate refused is a hit, for the Proxy, with no heal"
  // A phase whose only row changes the units the area selects (the shape of Energy Auger's
  // row 217926, text 263097 "Allies in the field gain ...") selects the allies the same way
  // and answers each at once as a hit: no tell, no roll, no seed byte; the row names no
  // caster, so the caster is not one of them.
  let #(attacker, selection) =
    proxied_by(emission_changing(count: 2), [31, 32, 33])
  assert list.map(selection.players, fn(address) { address.unit_id })
    == [32, 33]
    as "a change of the area's units and no heal or Proxy: the two nearest allies, in the area's order"
  assert selection.acts_on_each_unit && selection.heals == []
    as "the phase answers its allies and tells no heal"
  assert strike.entropy_needed(
      selection:,
      caster: strike_support.caster_unit_id,
    )
    == 0
    as "an ally selected for a change takes no seed byte"
  let #(opened, effects) =
    strike.begin(
      strike: strike.new(),
      selection:,
      attacker:,
      formulas: rating_support.formulas(),
      entropy: <<>>,
      gate: strike_support.passes_all(),
      now: at(ms: 1000),
    )
  assert strike_support.players_told(effects:) == []
    && strike_support.creatures_told(effects:) == []
    as "no ally is told anything for the selection"
  let assert [#(_, struck, _)] = strike_support.rounds_closed(effects:)
    as "the round has nothing to wait for and closes at once"
  assert struck
    == [hit_of(unit_id: 32, heals: []), hit_of(unit_id: 33, heals: [])]
    as "each ally is answered as a hit with no heal landed, in the area's order"
  assert opened == strike.new() as "no round stays open"
  let around = fn(areas, sight, picture) {
    strike.select(
      asked: go(primary_target: 7, spell4_id: 58_841),
      attacker: healer(sight: list.map(sight, fn(unit_id) { ally(unit_id:) })),
      picture: dict.from_list(picture),
      areas:,
      now_ms: 1000,
    )
    |> fn(selection) {
      list.map(selection.players, fn(address) { address.unit_id })
    }
  }
  let crowd = [
    #(7, player_at(x: 0.0, z: -2.0)),
    #(
      20,
      strike_support.creature_at(
        x: 0.0,
        z: -5.0,
        alive: True,
        attackable: Attackable(exile: True, dominion: True),
      ),
    ),
    #(32, player_at(x: 0.0, z: -4.0)),
    #(33, player_at(x: 0.0, z: -3.0)),
    #(34, player_at(x: 0.0, z: -6.0)),
  ]
  assert around(emission_changing(count: 4), [7, 32, 34], crowd) == [32, 34]
    as "the caster, a creature and an ally with no address in the caster's sight (33) inside the cone are not selected"
  // A phase whose only row is a Proc the area's units hold (the shape of Healing Salve's row
  // 86457, text 315682 "yourself and N allies") selects the allies as the changes above do: it
  // names no caster, so the caster is not one of them, and a creature or an ally the caster has
  // no address for is not.
  assert around(emission_procing(count: 4), [7, 32, 34], crowd) == [32, 34]
    as "a Proc held by the area's units: the caster, a creature and an ally with no address in sight are not selected"
  let #(attacker, selection) =
    proxied_by(emission_procing(count: 2), [31, 32, 33])
  assert list.map(selection.players, fn(address) { address.unit_id })
    == [32, 33]
    as "a Proc held by the area's units and no heal or Proxy: the two nearest allies, in the area's order"
  assert selection.acts_on_each_unit && selection.heals == []
    as "the phase answers its allies and tells no heal"
  assert strike.entropy_needed(
      selection:,
      caster: strike_support.caster_unit_id,
    )
    == 0
    as "an ally selected for a Proc takes no seed byte"
  let #(_, effects) =
    strike.begin(
      strike: strike.new(),
      selection:,
      attacker:,
      formulas: rating_support.formulas(),
      entropy: <<>>,
      gate: strike_support.passes_all(),
      now: at(ms: 1000),
    )
  assert strike_support.players_told(effects:) == []
    as "no ally is told a strike for a Proc: it is held by the cast's change"
  let assert [#(_, struck, _)] = strike_support.rounds_closed(effects:)
    as "the round has nothing to wait for and closes at once"
  assert struck
    == [hit_of(unit_id: 32, heals: []), hit_of(unit_id: 33, heals: [])]
    as "each ally is answered as a hit with no heal landed, in the area's order"
  assert around(party_only(emission_changing(count: 2)), [31, 32, 33], three)
    == []
    as "valid targets 16 take the caster's party only (Defense Grid's 54475), and the caster is in no group, so no ally is selected"
  let kick =
    strike.select(
      asked: go(primary_target: 7, spell4_id: 58_591),
      attacker: healer(sight: [ally(unit_id: 32)]),
      picture: dict.from_list([
        #(32, player_at(x: 0.0, z: -4.0)),
        #(
          20,
          strike_support.creature_at(
            x: 0.0,
            z: -5.0,
            alive: True,
            attackable: Attackable(exile: True, dominion: True),
          ),
        ),
      ]),
      areas: spell_tables.fixture_areas(),
      now_ms: 1000,
    )
  assert kick.players == []
    as "Kick's area is a foe's: it selects creatures only, never the player in its cone"
  assert list.map(kick.units, fn(aimed) { aimed.unit_id }) == [20]
    as "the control: the same picture gives Kick's area the creature 20, so the case above is a friendly area's choice"
}

type CasterRow {
  CasterRow(
    reason: String,
    areas: spell_area.Areas,
    caster_missing: Int,
    picture: List(#(Int, shown.Shown)),
    selected: List(Int),
  )
}

/// The caster is one of the candidates of an area whose spell's target mechanic counts it
/// (flags bit 0x20, `target_mechanic.counts_caster`), whatever its heal rows name, at distance 0 from its centre
/// and with no shape test (the server's choice; the text 195454 of Triage reads "yourself or an
/// ally based on who has the lowest health", and Spell4 27972 "ST smart heal"), ranked by the
/// health it misses from the vitals it holds, as an ally is. Emission's own row does not count
/// it, so the rows that expect the caster make it (`counting_the_caster`). The caster stands at
/// the centre of Emission's cone, which its 1.2 m hit radius reaches from 1 m ahead, so only the
/// row whose area starts 5 m out (Spell4AoeTargetConstraints 662 edited to minRange 5) puts it
/// outside the hit shape, as it does the ally 2 m ahead. A caster at full health among allies
/// at full health is taken first (distance 0, the first guess marked in `area`).
pub fn an_area_that_counts_its_caster_takes_it_as_a_candidate_by_its_health_whatever_its_rows_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let full = fn(x, z) { hurt_at(x:, z:, missing: 0) }
  list.each(
    [
      CasterRow(
        "the caster misses the most, count 1: it is selected and no ally is",
        counting_the_caster(emission_by_health_at_the_area_alone(count: 1)),
        4000,
        [#(32, hurt_at(x: 0.0, z: -4.0, missing: 800))],
        [7],
      ),
      CasterRow(
        "an ally misses more than the caster, count 1: the ally is selected, not the caster",
        counting_the_caster(emission_by_health_at_the_area_alone(count: 1)),
        200,
        [#(32, hurt_at(x: 0.0, z: -4.0, missing: 900))],
        [32],
      ),
      CasterRow(
        "equal missing health, count 1: the caster first, at distance 0",
        counting_the_caster(emission_by_health_at_the_area_alone(count: 1)),
        500,
        [#(32, hurt_at(x: 0.0, z: -4.0, missing: 500))],
        [7],
      ),
      CasterRow(
        "count 2: the caster and the ally missing the most, in the order of their missing health",
        counting_the_caster(emission_by_health_at_the_area_alone(count: 2)),
        500,
        [
          #(32, hurt_at(x: 0.0, z: -4.0, missing: 100)),
          #(33, hurt_at(x: 0.0, z: -7.0, missing: 800)),
        ],
        [33, 7],
      ),
      CasterRow(
        "count 2: an ally behind the caster, outside the cone, is not selected whatever it misses, and the caster standing outside the cone still is",
        counting_the_caster(emission_by_health_at_the_area_alone(count: 2)),
        20,
        [
          #(32, hurt_at(x: 0.0, z: -4.0, missing: 10)),
          #(35, hurt_at(x: 0.0, z: 6.0, missing: 4999)),
        ],
        [7, 32],
      ),
      CasterRow(
        "an area that starts 5 m out leaves the caster, at its centre, outside the hit shape, and the ally 2 m ahead: the caster is still a candidate, the ally in range is selected, and the ally 2 m ahead is not whatever it misses",
        counting_the_caster(emission_by_health(
          flags: 4,
          count: 2,
          min_range: 5.0,
        )),
        4000,
        [
          #(32, hurt_at(x: 0.0, z: -2.0, missing: 4999)),
          #(33, hurt_at(x: 0.0, z: -7.0, missing: 800)),
        ],
        [7, 33],
      ),
      CasterRow(
        "a row aimed at the primary target and the area (targetFlags 6), the caster missing the most, count 1: the area finds the caster, which takes the one place",
        counting_the_caster(emission_by_health(
          flags: 6,
          count: 1,
          min_range: 0.0,
        )),
        4000,
        [#(32, hurt_at(x: 0.0, z: -4.0, missing: 800))],
        [7],
      ),
      CasterRow(
        "the caster and every ally at full health, count 1: the caster, at distance 0 (a guess: the client names no order)",
        counting_the_caster(emission_by_health_at_the_area_alone(count: 1)),
        0,
        [#(32, full(0.0, -4.0)), #(33, full(0.0, -7.0))],
        [7],
      ),
      CasterRow(
        "ordered by lowest health, count 1: the caster, who holds the least, is selected",
        counting_the_caster(emission_ordered(
          areas: emission_by_health_at_the_area_alone(count: 1),
          order: area.LowestHealth,
          count: 1,
        )),
        4000,
        [#(32, hurt_at(x: 0.0, z: -4.0, missing: 800))],
        [7],
      ),
      CasterRow(
        "ordered by lowest health, count 1: the ally holds less than the caster and is selected",
        counting_the_caster(emission_ordered(
          areas: emission_by_health_at_the_area_alone(count: 1),
          order: area.LowestHealth,
          count: 1,
        )),
        200,
        [#(32, hurt_at(x: 0.0, z: -4.0, missing: 900))],
        [32],
      ),
      CasterRow(
        "a row that names the caster (Emission's heal row, targetFlags 5), the caster missing the most, count 2: the caster takes one of the two places, once",
        counting_the_caster(emission_areas(
          order: area.MissingMostHealth,
          count: 2,
        )),
        4000,
        [
          #(32, hurt_at(x: 0.0, z: -4.0, missing: 100)),
          #(33, hurt_at(x: 0.0, z: -7.0, missing: 800)),
          #(34, hurt_at(x: 0.0, z: -9.0, missing: 300)),
        ],
        [7, 33],
      ),
      CasterRow(
        "the same spell with no flag to count the caster: the two allies missing the most",
        emission_areas(order: area.MissingMostHealth, count: 2),
        4000,
        [
          #(32, hurt_at(x: 0.0, z: -4.0, missing: 100)),
          #(33, hurt_at(x: 0.0, z: -7.0, missing: 800)),
          #(34, hurt_at(x: 0.0, z: -9.0, missing: 300)),
        ],
        [33, 34],
      ),
    ],
    fn(row) {
      let ids = list.map(row.picture, fn(entry) { entry.0 })
      let attacker =
        healer(sight: list.map(ids, fn(unit_id) { ally(unit_id:) }))
      let selection =
        strike.select(
          asked: go(primary_target: 7, spell4_id: 58_841),
          attacker: strike.Attacker(
            ..attacker,
            vitals: damage.Vitals(
              health: player_state_support.full_health - row.caster_missing,
              max_health: player_state_support.full_health,
              shield: 0,
              max_shield: 0,
            ),
          ),
          picture: dict.from_list(row.picture),
          areas: row.areas,
          now_ms: 1000,
        )
      assert selection.area == row.selected as row.reason
      assert list.map(selection.players, fn(address) { address.unit_id })
        == row.selected
        as row.reason
      assert selection.heals != []
        as "the phase's heal rows are told whenever the area selected a player"
    },
  )
}

/// What `strike.select` of the spell selects for a cast on `primary_target`, by a caster at the
/// origin missing `caster_missing` health, with every unit of the picture in its sight.
fn selected_around(
  areas areas: spell_area.Areas,
  spell4_id spell4_id: Int,
  primary_target primary_target: Int,
  caster_missing caster_missing: Int,
  picture picture: List(#(Int, shown.Shown)),
) -> Selection {
  selected_in_group(
    group_id: 0,
    areas:,
    spell4_id:,
    primary_target:,
    caster_missing:,
    picture:,
  )
}

/// `selected_around` for a caster in the group `group_id`.
fn selected_in_group(
  group_id group_id: Int,
  areas areas: spell_area.Areas,
  spell4_id spell4_id: Int,
  primary_target primary_target: Int,
  caster_missing caster_missing: Int,
  picture picture: List(#(Int, shown.Shown)),
) -> Selection {
  let ids = list.map(picture, fn(entry) { entry.0 })
  let attacker = healer(sight: list.map(ids, fn(unit_id) { ally(unit_id:) }))
  strike.select(
    asked: go(primary_target:, spell4_id:),
    attacker: strike.Attacker(
      ..attacker,
      group_id:,
      vitals: damage.Vitals(
        health: player_state_support.full_health - caster_missing,
        max_health: player_state_support.full_health,
        shield: 0,
        max_shield: 0,
      ),
    ),
    picture: dict.from_list(picture),
    areas:,
    now_ms: 1000,
  )
}

type AllyCentreRow {
  AllyCentreRow(
    reason: String,
    caster_missing: Int,
    picture: List(#(Int, shown.Shown)),
    selected: List(Int),
  )
}

/// A child cast on an ally centres its area on that ally, where the picture puts it
/// (`shown.strike_centre_of`), so the caster, which stands at distance 0 only in an area
/// centred on itself, is one candidate of the area like any ally: the area's own shape tests it
/// from where it stands. Warden's child 36660 (Spell4Effects 76991, a heal of targetFlags 4 at
/// the area 766: order 5, 5 targets, a circle of 12 m, TelegraphDamage 1244 on the cast's
/// target; text 246578: "nearby allies" of "the most injured ally") is cast on the ally 31
/// by its parent's Proxy. Emission's rows stand in for the two cases Warden's do not hold: its
/// area placed on the target as Warden's is (its hit made a circle of 15 m with no offset, which
/// the load builds), with the caster 8 m from the ally inside it,
/// a heal of flags 4 selects the caster and one of flags 5, which names it, never does; and its
/// area on the caster, as the fixture's is, stays centred on the caster whoever the child is
/// cast on, so the caster is found at distance 0 beside the allies of the caster's own cone.
pub fn a_child_cast_on_an_ally_selects_its_area_around_that_ally_and_the_caster_is_a_candidate_only_inside_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let warden_child = 36_660
  let areas = spell_area.areas(tables: client_tables.shared())
  let assert Ok(warden) =
    spell_area.of_spell(areas:, spell4_id: Spell4Id(warden_child))
    as "Warden's child is in the areas, since Warden is planned"
  let assert Some(row) = warden.row as "Warden's child has an area row"
  assert row
    == area.Row(
      min_range: 0.0,
      max_range: 12.0,
      degrees: row.degrees,
      target_count: 5,
      order: area.MissingMostHealth,
    )
    as "Spell4AoeTargetConstraints 766 takes 5 units of 12 m, by missing health"
  list.each(
    [
      AllyCentreRow(
        "the allies within 12 m of the ally, by missing health, the ally itself among them; the ally 9 m past the edge is not",
        0,
        [
          #(31, hurt_at(x: 30.0, z: 0.0, missing: 100)),
          #(32, hurt_at(x: 30.0, z: 8.0, missing: 500)),
          #(33, hurt_at(x: 30.0, z: -5.0, missing: 900)),
          #(34, hurt_at(x: 30.0, z: 11.0, missing: 300)),
          #(35, hurt_at(x: 30.0, z: 21.0, missing: 4999)),
        ],
        [33, 32, 34, 31],
      ),
      AllyCentreRow(
        "an ally 10 m from the caster and 20 m from the ally is not selected, whatever it misses",
        0,
        [
          #(31, hurt_at(x: 30.0, z: 0.0, missing: 100)),
          #(35, hurt_at(x: 10.0, z: 0.0, missing: 4000)),
        ],
        [31],
      ),
      AllyCentreRow(
        "the caster 8 m from the ally and missing the most is selected, first",
        4000,
        [#(31, hurt_at(x: 8.0, z: 0.0, missing: 100))],
        [7, 31],
      ),
      AllyCentreRow(
        "the caster 20 m from the ally and missing the most is not selected: it stands at distance 0 only in an area centred on itself",
        4000,
        [#(31, hurt_at(x: 20.0, z: 0.0, missing: 100))],
        [31],
      ),
    ],
    fn(row) {
      let selection =
        selected_around(
          areas:,
          spell4_id: warden_child,
          primary_target: 31,
          caster_missing: row.caster_missing,
          picture: row.picture,
        )
      assert selection.area == row.selected as row.reason
      assert list.map(selection.players, fn(address) { address.unit_id })
        == row.selected
        as row.reason
    },
  )
  // Barrier's child 41369 (Spell4Effects 92788, a change of the allies of its area, beside the
  // Proxy 92796 that starts a child on each) selects its area 429 (360 degrees, 3 targets, by
  // missing health) around the ally 31 the parent's area found, from the units inside its hit
  // circle of 8 m (TelegraphDamage 11329, param00 8.0), whether or not they stand inside the
  // parent's 180 degrees: the ally 32, 7 m from the ally 31 and 4 m behind the caster, is
  // selected, and the ally 33, 11 m from it, is not. Each ally selected is told the child's
  // shield row 94870, which waits 10 ms (Spell4Effects 94870 delayTime).
  let barrier_picture = [
    #(31, hurt_at(x: 0.0, z: -3.0, missing: 100)),
    #(32, hurt_at(x: 0.0, z: 4.0, missing: 500)),
    #(33, hurt_at(x: 0.0, z: 8.0, missing: 900)),
  ]
  let barrier =
    selected_around(
      areas:,
      spell4_id: 41_369,
      primary_target: 31,
      caster_missing: 0,
      picture: barrier_picture,
    )
  assert barrier.area == [32, 31]
    as "the ally 32, 7 m from the ally the child is cast on, is selected, and the ally 33, 11 m from it, is not"
  assert list.map(barrier.players, fn(address) { address.unit_id }) == [32, 31]
    as "each ally selected is a player the go answers, once"
  let #(_, effects) =
    strike.begin(
      strike: strike.new(),
      selection: barrier,
      attacker: healer(
        sight: list.map([31, 32, 33], fn(id) { ally(unit_id: id) }),
      ),
      formulas: rating_support.formulas(),
      entropy: strike_support.seed_for(selection: barrier),
      gate: strike_support.passes_all(),
      now: at(ms: 1000),
    )
  assert list.filter_map(effects, fn(effect) {
      case effect {
        strike.TellPlayerStrike(address:, strike:) ->
          Ok(#(
            address.unit_id,
            list.map(strike.heals, fn(heal) {
              #(heal.effect_id.value, heal.delay_ms)
            }),
          ))
        _ -> Error(Nil)
      }
    })
    == [#(32, [#(94_870, 10)]), #(31, [#(94_870, 10)])]
    as "each ally selected is told the delayed shield once, in the area's order"
  // The caster is 8 m ahead of the ally 31 (ahead is toward -z), inside Emission's circle of
  // 15 m around it, and the ally 33 is 6 m ahead of it.
  let near_caster = [
    #(31, hurt_at(x: 0.0, z: 8.0, missing: 100)),
    #(33, hurt_at(x: 0.0, z: 2.0, missing: 300)),
  ]
  assert selected_around(
      areas: counting_the_caster(emission_by_health_on_its_target(
        flags: 4,
        count: 5,
        min_range: 0.0,
      )),
      spell4_id: 58_841,
      primary_target: 31,
      caster_missing: 4000,
      picture: near_caster,
    ).area
    == [7, 33, 31]
    as "the control: a spell that counts its caster takes it inside the cone around the ally, with the ally and the one 6 m on"
  assert selected_around(
      areas: emission_by_health_on_its_target(
        flags: 5,
        count: 5,
        min_range: 0.0,
      ),
      spell4_id: 58_841,
      primary_target: 31,
      caster_missing: 4000,
      picture: near_caster,
    ).area
    == [33, 31]
    as "a spell that does not count its caster never takes it as a candidate of the area"
  assert selected_around(
      areas: counting_the_caster(emission_by_health(
        flags: 4,
        count: 5,
        min_range: 0.0,
      )),
      spell4_id: 58_841,
      primary_target: 31,
      caster_missing: 4000,
      picture: [
        #(31, hurt_at(x: 0.0, z: 40.0, missing: 100)),
        #(33, hurt_at(x: 0.0, z: -6.0, missing: 300)),
      ],
    ).area
    == [7, 33]
    as "an area placed on the caster is centred on it, whoever the child is cast on: the caster at distance 0 and the ally in its cone, the ally 40 m off out of it"
}

/// Affinity's Spell4 39063 (Spell4Effects 207513, a Proxy at the area that starts the child
/// 79079 on each unit the area strikes, 250 ms after the go) is beneficial and holds no foe row,
/// so its area finds allies (Closest, 1 target, a beam 3.5 m wide and 34 m long, TelegraphDamage
/// 7664): the ally inside it is
/// selected, to start the child on, and a foe creature inside it is not struck, where a spell
/// that hits foes starts it on each one. The control is the same area read as a foe's.
pub fn a_friendly_areas_proxy_at_the_area_selects_the_allies_and_no_foe_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let affinity = 39_063
  let areas = spell_area.areas(tables: client_tables.shared())
  let assert Ok(friendly) =
    spell_area.of_spell(areas:, spell4_id: Spell4Id(affinity))
    as "Affinity is in the areas"
  assert friendly.finds_allies as "Affinity's area finds allies"
  let assert Ok(phase) =
    spell_area.phase(spell: friendly, phase: 0, spent: None)
    as "Affinity has a first phase"
  assert phase.selects_area
    as "the Proxy that starts its child on each struck unit makes the phase select the area"
  let selected_by = fn(area) {
    strike.select(
      asked: go(primary_target: 7, spell4_id: affinity),
      attacker: healer(sight: [ally(unit_id: 31)]),
      picture: dict.from_list([
        #(
          20,
          strike_support.creature_at(
            x: 0.0,
            z: -10.0,
            alive: True,
            attackable: Attackable(exile: True, dominion: True),
          ),
        ),
        #(31, player_at(x: 0.0, z: -12.0)),
      ]),
      areas: dict.from_list([#(affinity, area)]),
      now_ms: 1000,
    )
  }
  let selection = selected_by(friendly)
  assert list.map(selection.players, fn(address) { address.unit_id }) == [31]
    as "the ally 12 m ahead is selected, to start the child on"
  assert selection.units == []
    as "a foe creature 10 m away is not struck by a friendly area, so no child starts on it"
  let as_foes =
    selected_by(spell_area.SpellArea(..friendly, finds_allies: False))
  assert list.map(as_foes.units, fn(aimed) { aimed.unit_id }) == [20]
    as "the control: read as a foe's area it strikes the creature 20, so the case above is the friendly area's choice"
  assert as_foes.players == [] as "and it selects no player"
}

/// A selection of the player 9 for the heal rows `heals`, with the creatures `units` in
/// the area, each struck by one damage row.
fn selection_of(
  units units: List(Int),
  heals heals: List(spell_area.GoHeal),
) -> Selection {
  Selection(
    asked: go(primary_target: 9, spell4_id: mind_over_body),
    units: list.map(units, fn(unit_id) { strike.Aimed(unit_id:, life: 3) }),
    area: units,
    blows: case units {
      [] -> []
      [_, ..] -> [strike_support.damage_effect()]
    },
    ticking: [],
    controls: [],
    gates: [],
    players: [ally(unit_id: 9)],
    acts_on_each_unit: False,
    leaves_out_primary: False,
    heals:,
    stacks: [],
    foe: None,
  )
}

fn begun(
  state state: strike.State,
  selection selection: Selection,
) -> #(strike.State, List(Effect)) {
  strike.begin(
    strike: state,
    selection:,
    attacker: healer(sight: [ally(unit_id: 9)]),
    formulas: rating_support.formulas(),
    entropy: strike_support.seed_for(selection:),
    gate: strike_support.passes_all(),
    now: at(ms: 1000),
  )
}

/// What a begun round tells, in order: a creature's unit, or a player's unit and its strike.
type Told {
  ToldCreature(unit_id: Int)
  ToldPlayer(address: PlayerAddress, strike: strike_tell.PlayerStrike)
  Started(after_ms: Int)
}

fn told(effects effects: List(Effect)) -> List(Told) {
  list.map(
    strike_support.only(effects:, kinds: [
      strike_support.CreatureTold,
      strike_support.PlayerTold,
      strike_support.TimerStarted,
    ]),
    fn(effect) {
      case effect {
        strike.TellStrike(unit_id:, ..) -> ToldCreature(unit_id:)
        strike.TellPlayerStrike(address:, strike:) ->
          ToldPlayer(address:, strike:)
        strike.StartTimer(after_ms:, ..) -> Started(after_ms:)
        _ -> panic as "only the tells and the started timers were kept"
      }
    },
  )
}

/// The strike the caster's connection 2 in its first stay tells the player 9 for the
/// cast 5 with the caster's outgoing multiplier 1.25.
fn heal_strike_of(
  heals heals: List(#(effect_kind.Vital, Int)),
) -> strike_tell.PlayerStrike {
  strike_support.heal_strike(
    from: map_support.address(number: 2),
    cast_id: 5,
    unit_id: 9,
    outgoing: 1.25,
    heals:,
  )
}

pub fn a_go_at_a_player_tells_its_connection_each_row_once_with_the_casters_outgoing_multiplier_in_plan_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let health_row = {
    let assert [row] = mind_over_body_heals()
      as "Mind Over Body's first phase holds the one heal 62019"
    row
  }
  // No real row is a shield heal of its own formula in a spell that also heals health, so
  // the second row is the real one with another id, vital and a flat formula.
  let shield_row =
    spell_area.GoHeal(
      ..health_row,
      effect_id: Spell4EffectsId(62_020),
      vital: effect_kind.Shield,
      formula: damage.Formula(multiplier: 1.0, base: 50.0, parameters: []),
    )
  list.each(
    [
      #(
        "one instant health row gives one tell of 121 to connection 3 and one 1000 ms timer, and no strike of a creature",
        selection_of(units: [], heals: [health_row]),
        [
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: heal_strike_of(heals: [#(effect_kind.Health, 121)]),
          ),
          Started(after_ms: 1000),
        ],
      ),
      #(
        "two rows are told in the plan's order, each with its own amount",
        selection_of(units: [], heals: [health_row, shield_row]),
        [
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: heal_strike_of(heals: [
              #(effect_kind.Health, 121),
              #(effect_kind.Shield, 50),
            ]),
          ),
          Started(after_ms: 1000),
        ],
      ),
      #(
        "a creature in the area is told first and the player after it, each unit once",
        selection_of(units: [10], heals: [health_row]),
        [
          ToldCreature(unit_id: 10),
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: heal_strike_of(heals: [#(effect_kind.Health, 121)]),
          ),
          Started(after_ms: 1000),
        ],
      ),
    ],
    fn(row) {
      let #(reason, selection, expected) = row
      let #(_, effects) = begun(state: strike.new(), selection:)
      assert told(effects:) == expected as reason
    },
  )
  // A heal row aimed at the caster and the area, whose area found the allies 11 and 12
  // (Emission's row 141384 is of this aim), is told to each ally in selection order, after
  // the creatures' strikes, and each ally's place is its own: the round stays open until
  // both have answered. An ally whose gate fails has no tell and no place.
  let area_row =
    spell_area.GoHeal(..health_row, aim: spell_plan.AimsAtCasterAndArea)
  let allies = fn(unit_ids: List(Int)) {
    Selection(
      ..selection_of(units: [10], heals: [area_row]),
      players: list.map(unit_ids, fn(unit_id) { ally(unit_id:) }),
      area: [10, ..unit_ids],
    )
  }
  let heal_strike_on = fn(unit_id) {
    strike_support.heal_strike(
      from: map_support.address(number: 2),
      cast_id: 5,
      unit_id:,
      outgoing: 1.25,
      heals: [#(effect_kind.Health, 121)],
    )
  }
  let refuses_unit_12 = fn(_, side, _, rolls) {
    case side {
      cast_state.UnitSide(unit_id: 12) -> #(cast_state.GateFails, rolls)
      cast_state.UnitSide(..) | cast_state.CasterSide -> #(
        cast_state.Starts,
        rolls,
      )
    }
  }
  let #(state, effects) =
    begun(state: strike.new(), selection: allies([11, 12]))
  assert told(effects:)
    == [
      ToldCreature(unit_id: 10),
      ToldPlayer(address: ally(unit_id: 11), strike: heal_strike_on(11)),
      ToldPlayer(address: ally(unit_id: 12), strike: heal_strike_on(12)),
      Started(after_ms: 1000),
    ]
    as "two allies the area found: one strike each, in selection order, after the creature's"
  let answer = fn(state, unit_id) {
    strike.player_answered(
      strike: state,
      answer: PlayerAnswered(
        key: strike_tell.Key(
          cast_id: 5,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id:,
        ),
        outcome: HealsLanded([first_heal()]),
      ),
      now: at(ms: 1100),
    )
  }
  let #(state, _) =
    strike.answered(
      strike: state,
      answer: strike_tell.Answered(
        key: strike_tell.Key(
          cast_id: 5,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id: 10,
        ),
        outcome: strike_tell.Landed(
          descriptions: [],
          controls: [],
          armor_removed: 0,
          gates_passed: [],
          stack: None,
        ),
      ),
      now: at(ms: 1050),
    )
  let #(state, after_first) = answer(state, 11)
  assert after_first == []
    as "the round waits for the second ally: it holds a place of its own"
  let #(_, after_second) = answer(state, 12)
  assert after_second
    == closed_with(in_area: [10, 11, 12], struck: [
      creature_hit(),
      hit_of(unit_id: 11, heals: [first_heal()]),
      hit_of(unit_id: 12, heals: [first_heal()]),
    ])
    as "the go lists the creature, then each ally in selection order"
  let #(state, effects) =
    strike.begin(
      strike: strike.new(),
      selection: allies([11, 12]),
      attacker: healer(sight: [ally(unit_id: 11), ally(unit_id: 12)]),
      formulas: rating_support.formulas(),
      entropy: strike_support.seed_for(selection: allies([11, 12])),
      gate: refuses_unit_12,
      now: at(ms: 1000),
    )
  assert told(effects:)
    == [
      ToldCreature(unit_id: 10),
      ToldPlayer(address: ally(unit_id: 11), strike: heal_strike_on(11)),
      Started(after_ms: 1000),
    ]
    as "the ally whose gate fails is told nothing"
  let #(state, _) =
    strike.answered(
      strike: state,
      answer: strike_tell.Answered(
        key: strike_tell.Key(
          cast_id: 5,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id: 10,
        ),
        outcome: strike_tell.Landed(
          descriptions: [],
          controls: [],
          armor_removed: 0,
          gates_passed: [],
          stack: None,
        ),
      ),
      now: at(ms: 1050),
    )
  let #(_, closed) = answer(state, 11)
  assert closed
    == closed_with(in_area: [10, 11, 12], struck: [
      creature_hit(),
      hit_of(unit_id: 11, heals: [first_heal()]),
    ])
    as "the round closes at the one ally's answer: the refused ally has no place to wait for"
}

// ---- the critical roll of a heal told to a player ----

/// The seed word whose fraction of 2^32 is just below 0.25: a roll that is critical at the
/// chance 0.25.
const below_a_quarter = 1_073_741_823

/// The seed word whose fraction of 2^32 is exactly 0.25: not below the chance 0.25.
const a_quarter = 1_073_741_824

/// The seed word whose fraction of 2^32 is 0.2: below 0.25, and above 0.15 (0.25 less a
/// deflect of 0.1).
const a_fifth = 858_993_459

/// The caster `healer` with a crit chance of `chance` at the severity 1.5 (Spell4Effects
/// 62019 x 1.5: 121 is 182).
fn critical_healer(
  sight sight: List(PlayerAddress),
  chance chance: Float,
) -> Attacker {
  let base = healer(sight:)
  let with_property = fn(properties, property, flat, effect_id) {
    properties_support.with_modifier(
      properties:,
      source: cast_support.source_of(cast_id: 163, effect_id:),
      modifier: unit_properties.Change(
        property:,
        mode: 1,
        multiplier: 0.0,
        flat:,
        per_level: 0.0,
      ),
    )
  }
  strike.Attacker(
    ..base,
    properties: base.properties
      |> with_property(unit_properties.base_crit_chance, chance, 1901)
      |> with_property(
        unit_properties.critical_hit_severity_multiplier,
        1.5,
        1902,
      ),
  )
}

/// Mind Over Body's one heal row: Spell4Effects 62019, 121 for the healer.
fn health_row() -> spell_area.GoHeal {
  let assert [row] = mind_over_body_heals()
    as "Mind Over Body's first phase holds the one heal 62019"
  row
}

/// A second row of the same go, the real one with another id, vital and a flat formula: a
/// shield heal of 50 (no real row is a shield heal of its own formula in a spell that also
/// heals health).
fn shield_row() -> spell_area.GoHeal {
  spell_area.GoHeal(
    ..health_row(),
    effect_id: Spell4EffectsId(62_020),
    vital: effect_kind.Shield,
    formula: damage.Formula(multiplier: 1.0, base: 50.0, parameters: []),
  )
}

/// A second health row of the same go: the real one with another id and a flat formula of 50.
fn second_row() -> spell_area.GoHeal {
  spell_area.GoHeal(
    ..health_row(),
    effect_id: Spell4EffectsId(62_020),
    formula: damage.Formula(multiplier: 1.0, base: 50.0, parameters: []),
  )
}

/// A row as the connection tells it: the row `index` of the go (id 62019 + index).
fn told_row(
  index index: Int,
  vital vital: effect_kind.Vital,
  amount amount: Int,
  critical critical: Bool,
) -> strike_tell.HealTell {
  strike_tell.HealTell(
    effect_id: Spell4EffectsId(62_019 + index),
    vital:,
    amount:,
    critical:,
    delay_ms: 0,
    extra: None,
  )
}

/// The strike the caster's connection 2 tells the player `unit_id` for the cast 5 with
/// these rows.
fn told_rows(
  unit_id unit_id: Int,
  rows rows: List(strike_tell.HealTell),
) -> strike_tell.PlayerStrike {
  strike_support.heal_strike_of_rows(
    from: map_support.address(number: 2),
    cast_id: 5,
    unit_id:,
    outgoing: 1.25,
    heals: rows,
  )
}

/// The go of `selection` begun by `attacker` on a seed of `prefix` zero bytes (the units',
/// the gates' and the throws' bytes) and then these heal words, each 4 bytes.
fn begun_rolling(
  selection selection: Selection,
  attacker attacker: Attacker,
  prefix prefix: Int,
  words words: List(Int),
) -> #(strike.State, List(Effect)) {
  strike.begin(
    strike: strike.new(),
    selection:,
    attacker:,
    formulas: rating_support.formulas(),
    // The words after the ones given miss every chance.
    entropy: list.fold(
      list.append(words, list.repeat(strike_support.missing_word, 8)),
      <<0:size({ prefix * 8 })>>,
      fn(seed, word) { <<seed:bits, word:size(32)>> },
    ),
    gate: strike_support.passes_all(),
    now: at(ms: 1000),
  )
}

/// The one strike told to the player 9 by a go begun on these words.
fn told_to_the_ally(
  selection selection: Selection,
  attacker attacker: Attacker,
  words words: List(Int),
) -> List(strike_tell.HealTell) {
  let #(_, effects) = begun_rolling(selection:, attacker:, prefix: 0, words:)
  let assert [ToldPlayer(strike:, ..), Started(after_ms: 1000)] = told(effects:)
    as "a go of heals alone tells the player 9 once and starts the timer"
  strike.heals
}

pub fn a_heal_told_to_a_player_is_critical_when_its_roll_is_below_the_casters_crit_chance_test() -> Nil {
  use <- owned_test.run(60_000)
  // The caster's crit chance 0.25 and severity 1.5 (GameFormula 1231 and 1232, text 449461
  // and 449466): a roll below the chance makes the row critical and its amount the
  // severity times as much, 121 x 1.5 = 181.5 is 182 (half away from zero), taken before
  // the multipliers of the two players.
  let selection = selection_of(units: [], heals: [health_row()])
  let attacker = critical_healer(sight: [ally(unit_id: 9)], chance: 0.25)
  assert strike.entropy_needed(
      selection:,
      caster: strike_support.caster_unit_id,
    )
    == 8
    as "a critical and a multi-heal word for the one heal row told to the one player"
  list.each(
    [
      #(
        "a roll just below the chance: critical, 182",
        below_a_quarter,
        told_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 182,
          critical: True,
        ),
      ),
      #(
        "a roll of 0: critical",
        0,
        told_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 182,
          critical: True,
        ),
      ),
      #(
        "a roll equal to the chance is not below it: a plain 121",
        a_quarter,
        told_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 121,
          critical: False,
        ),
      ),
      #(
        "a roll far above the chance: a plain 121",
        strike_support.missing_word,
        told_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 121,
          critical: False,
        ),
      ),
    ],
    fn(row) {
      let #(reason, word, expected) = row
      assert told_to_the_ally(selection:, attacker:, words: [word])
        == [expected]
        as reason
    },
  )
  assert told_to_the_ally(
      selection:,
      attacker: critical_healer(sight: [ally(unit_id: 9)], chance: 0.0),
      words: [0],
    )
    == [
      told_row(
        index: 0,
        vital: effect_kind.Health,
        amount: 121,
        critical: False,
      ),
    ]
    as "a caster with no chance rolls no critical, whatever the roll"
}

pub fn a_heal_told_to_a_player_ignores_any_deflect_test() -> Nil {
  use <- owned_test.run(60_000)
  // No critical deflect lowers a heal's chance (text 449462): the caster's chance is 0.25
  // and a roll of 0.2 is critical, where a deflect of 0.1 on the player would make the
  // chance 0.15 and the same roll a plain heal. The caster's connection is told no deflect
  // of the player and the rule takes none, so the roll meets the chance alone; the
  // player's own answer copies the critical it was told
  // (`a_critical_heal_a_player_applies_answers_as_critical_test`).
  assert told_to_the_ally(
      selection: selection_of(units: [], heals: [health_row()]),
      attacker: critical_healer(sight: [ally(unit_id: 9)], chance: 0.25),
      words: [a_fifth],
    )
    == [
      told_row(index: 0, vital: effect_kind.Health, amount: 182, critical: True),
    ]
    as "a roll of 0.2 meets the chance 0.25 whole"
}

pub fn a_shield_heal_told_to_a_player_takes_no_critical_roll_test() -> Nil {
  use <- owned_test.run(60_000)
  // A marked guess: no client code is traced for a shield heal's critical, and bezgelor's
  // heal formula for a shield heal has none, so a shield row draws no critical word and is
  // never critical; it draws its multi-heal word alone, since the character sheet puts a
  // multi-heal on "each application of damage or healing".
  let selection = selection_of(units: [], heals: [shield_row()])
  let attacker = critical_healer(sight: [ally(unit_id: 9)], chance: 0.25)
  assert strike.entropy_needed(
      selection:,
      caster: strike_support.caster_unit_id,
    )
    == 4
    as "a shield row draws its multi-heal word alone"
  assert told_to_the_ally(selection:, attacker:, words: [below_a_quarter])
    == [
      strike_tell.HealTell(
        effect_id: Spell4EffectsId(62_020),
        vital: effect_kind.Shield,
        amount: 50,
        critical: False,
        delay_ms: 0,
        extra: None,
      ),
    ]
    as "a shield row is a plain 50 even when a word below the chance is in the seed"
  assert strike.tick_entropy_needed(
      asked: cast_state.TickAsked(
        ..heal_tick_asked(effect_id: 80_077, tick: 1, unit_id: 9),
        what: cast_state.TellHeal(
          vital: effect_kind.Shield,
          formula: damage.Formula(multiplier: 1.0, base: 50.0, parameters: []),
          passed_in: None,
        ),
      ),
    )
    == 4
    as "a shield heal tick draws its multi-heal word alone too"
}

pub fn a_go_with_two_heal_rows_told_to_a_player_rolls_each_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let attacker = critical_healer(sight: [ally(unit_id: 9)], chance: 0.25)
  // A health row and a shield row: only the health row takes a critical word, and each row
  // takes a multi-heal word.
  let mixed = selection_of(units: [], heals: [health_row(), shield_row()])
  assert strike.entropy_needed(
      selection: mixed,
      caster: strike_support.caster_unit_id,
    )
    == 12
    as "the health row's critical word and a multi-heal word for each row"
  let shield =
    strike_tell.HealTell(
      effect_id: Spell4EffectsId(62_020),
      vital: effect_kind.Shield,
      amount: 50,
      critical: False,
      delay_ms: 0,
      extra: None,
    )
  assert told_to_the_ally(selection: mixed, attacker:, words: [below_a_quarter])
    == [
      told_row(index: 0, vital: effect_kind.Health, amount: 182, critical: True),
      shield,
    ]
    as "the health row is critical and the shield row stays plain"
  // Two health rows: the word of the first is the first word, of the second the second.
  let selection = selection_of(units: [], heals: [health_row(), second_row()])
  assert strike.entropy_needed(
      selection:,
      caster: strike_support.caster_unit_id,
    )
    == 16
    as "a critical and a multi-heal word for each of the two rows"
  assert told_to_the_ally(selection:, attacker:, words: [
      below_a_quarter,
      strike_support.missing_word,
    ])
    == [
      told_row(index: 0, vital: effect_kind.Health, amount: 182, critical: True),
      told_row(index: 1, vital: effect_kind.Health, amount: 50, critical: False),
    ]
    as "the first word is the first row's, the second the second's"
  assert told_to_the_ally(selection:, attacker:, words: [
      strike_support.missing_word,
      below_a_quarter,
    ])
    == [
      told_row(
        index: 0,
        vital: effect_kind.Health,
        amount: 121,
        critical: False,
      ),
      told_row(index: 1, vital: effect_kind.Health, amount: 75, critical: True),
    ]
    as "the words swapped: the rows swap"
  // Two rows and two players: the critical word of a row and a player is at
  // (row_index x players + player_index) x 4 bytes, rows in the plan's order and players in
  // the selection's, so the four words are (row 0, 9), (row 0, 12), (row 1, 9), (row 1, 12).
  let area = fn(row) {
    spell_area.GoHeal(..row, aim: spell_plan.AimsAtCasterAndArea)
  }
  let two_players =
    Selection(
      ..selection_of(units: [], heals: [
        area(health_row()),
        area(second_row()),
      ]),
      players: [ally(unit_id: 9), ally(unit_id: 12)],
      area: [9, 12],
    )
  assert strike.entropy_needed(
      selection: two_players,
      caster: strike_support.caster_unit_id,
    )
    == 32
    as "a critical and a multi-heal word for each of the two rows and each of the two players"
  let #(_, effects) =
    begun_rolling(selection: two_players, attacker:, prefix: 0, words: [
      strike_support.missing_word,
      below_a_quarter,
      below_a_quarter,
      strike_support.missing_word,
    ])
  assert told(effects:)
    == [
      ToldPlayer(
        address: ally(unit_id: 9),
        strike: told_rows(unit_id: 9, rows: [
          told_row(
            index: 0,
            vital: effect_kind.Health,
            amount: 121,
            critical: False,
          ),
          told_row(
            index: 1,
            vital: effect_kind.Health,
            amount: 75,
            critical: True,
          ),
        ]),
      ),
      ToldPlayer(
        address: ally(unit_id: 12),
        strike: told_rows(unit_id: 12, rows: [
          told_row(
            index: 0,
            vital: effect_kind.Health,
            amount: 182,
            critical: True,
          ),
          told_row(
            index: 1,
            vital: effect_kind.Health,
            amount: 50,
            critical: False,
          ),
        ]),
      ),
      Started(after_ms: 1000),
    ]
    as "each player takes the word of each row at its own slot"
}

pub fn entropy_for_a_go_with_a_heal_told_to_a_player_adds_words_after_the_throw_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 56250 (`table_rows -- Spell4Effects 56250`) is the one knockback state of
  // Spell4 30693: with two creatures the seed holds 2 x 12 bytes for their strikes and then
  // 2 x 8 draw bytes for the throw (`strike_test`); the heal words come after those, so
  // the offsets of the blows, gates and throws do not move.
  let spell = spell_tables.client_spell(spell4_id: 30_693)
  let assert [control] =
    spell_plan.controls_in_phase(spell:, phase: 0, spent: None)
    as "the spell's one state lands in phase 0"
  let area_row =
    spell_area.GoHeal(..health_row(), aim: spell_plan.AimsAtCasterAndArea)
  let with_players = fn(players) {
    Selection(
      ..selection_of(units: [10, 11], heals: [area_row]),
      controls: [control],
      players:,
      area: [10, 11, ..list.map(players, fn(address) { address.unit_id })],
    )
  }
  let selection = with_players([ally(unit_id: 9), ally(unit_id: 12)])
  assert strike.entropy_needed(
      selection:,
      caster: strike_support.caster_unit_id,
    )
    == 24 + 2 * 8 + 2 * 4 + 2 * 4 + 2 * 4
    as "24 bytes for the 2 units, 16 for the throws, a critical word for the one row and each of the 2 players, each unit's multi-hit word, then a multi-heal word for the row and each player"
  let attacker = critical_healer(sight: [ally(unit_id: 9)], chance: 0.25)
  let seed = <<
    0:size(96),
    0:size(96),
    0x40000000:size(32),
    0x80000000:size(32),
    0xC0000000:size(32),
    0x20000000:size(32),
    below_a_quarter:size(32),
    strike_support.missing_word:size(32),
    strike_support.missing_word:size(32),
    strike_support.missing_word:size(32),
    strike_support.missing_word:size(32),
    strike_support.missing_word:size(32),
  >>
  let begun_on = fn(selection) {
    let #(_, effects) =
      strike.begin(
        strike: strike.new(),
        selection:,
        attacker:,
        formulas: rating_support.formulas(),
        entropy: seed,
        gate: strike_support.passes_all(),
        now: at(ms: 1000),
      )
    effects
  }
  let effects = begun_on(selection)
  let throws =
    list.filter_map(effects, fn(effect) {
      case effect {
        strike.TellStrike(tell:, ..) ->
          case tell.controls {
            [told] ->
              case told.throw {
                Some(throw) -> Ok(throw.draws)
                None -> Error(Nil)
              }
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  assert throws
    == [
      forced_move.Draws(distance: 0.25, angle: 0.5),
      forced_move.Draws(distance: 0.75, angle: 0.125),
    ]
    as "the throws of the two creatures read the same bytes as without a heal"
  assert list.filter_map(told(effects:), fn(entry) {
      case entry {
        ToldPlayer(address:, strike:) -> Ok(#(address.unit_id, strike.heals))
        _ -> Error(Nil)
      }
    })
    == [
      #(9, [
        told_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 182,
          critical: True,
        ),
      ]),
      #(12, [
        told_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 121,
          critical: False,
        ),
      ]),
    ]
    as "the heal words follow the throws: the first is the player 9's, the second the player 12's"
  // The caster, when the area took it as a candidate, is told nothing and takes no word, so
  // the player after it takes the first.
  let with_caster =
    with_players([
      PlayerAddress(
        address: map_support.address(number: 2),
        unit_id: strike_support.caster_unit_id,
      ),
      ally(unit_id: 9),
    ])
  assert strike.entropy_needed(
      selection: with_caster,
      caster: strike_support.caster_unit_id,
    )
    == 24 + 2 * 8 + 4 + 2 * 4 + 4
    as "the caster in the area is no player to roll for: one critical word, the two creatures' multi-hit words and one multi-heal word"
  assert list.filter_map(told(effects: begun_on(with_caster)), fn(entry) {
      case entry {
        ToldPlayer(address:, strike:) -> Ok(#(address.unit_id, strike.heals))
        _ -> Error(Nil)
      }
    })
    == [
      #(9, [
        told_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 182,
          critical: True,
        ),
      ]),
    ]
    as "the player 9 takes the first word, whether or not the caster is before it"
}

// ---- the player's answer ----

type Input {
  /// The player 9 answers the strike told for key `cast_id`, phase `phase`, unit `unit_id`.
  PlayerSays(
    cast_id: Int,
    phase: Int,
    unit_id: Int,
    outcome: PlayerOutcome,
    at_ms: Int,
  )
  /// A creature's answer that its strike landed, under a key that names the unit `unit_id`.
  CreatureLands(unit_id: Int, at_ms: Int)
  TimerProcessed(at_ms: Int)
}

fn first_heal() -> strike_tell.HealLanded {
  HealLanded(
    effect_id: Spell4EffectsId(62_019),
    vital: effect_kind.Health,
    split: Split(amount: 121, shield: 0, health: 100, overheal: 21),
    critical: False,
    extra: None,
  )
}

fn second_heal() -> strike_tell.HealLanded {
  HealLanded(
    effect_id: Spell4EffectsId(62_020),
    vital: effect_kind.Shield,
    split: Split(amount: 50, shield: 50, health: 0, overheal: 0),
    critical: False,
    extra: None,
  )
}

fn says(outcome outcome: PlayerOutcome, at_ms at_ms: Int) -> Input {
  PlayerSays(cast_id: 5, phase: 0, unit_id: 9, outcome:, at_ms:)
}

/// The player 9's place in the go's list, as it is struck.
fn player_hit(heals heals: List(strike_tell.HealLanded)) -> cast_state.Struck {
  hit_of(unit_id: 9, heals:)
}

/// The player `unit_id`'s place in the go's list, as it is struck.
fn hit_of(
  unit_id unit_id: Int,
  heals heals: List(strike_tell.HealLanded),
) -> cast_state.Struck {
  cast_state.Hit(
    unit_id:,
    unit: cast_state.HitOtherPlayer(heals:),
    descriptions: [],
    controls: [],
    armor_removed: 0,
    ticking: [],
  )
}

fn creature_hit() -> cast_state.Struck {
  cast_state.Hit(
    unit_id: 10,
    unit: cast_state.HitCreature(life: 3),
    descriptions: [],
    controls: [],
    armor_removed: 0,
    ticking: [],
  )
}

/// The go of the round closing with `struck`, after the timer the go started is cancelled.
fn closed_with(
  in_area in_area: List(Int),
  struck struck: List(cast_state.Struck),
) -> List(Effect) {
  [
    strike.CancelTimer(timer: strike.strike_timer),
    strike.Went(
      asked: go(primary_target: 9, spell4_id: mind_over_body),
      in_area:,
      struck:,
      gates_passed: dict.new(),
      node_left_out: dict.new(),
      stack_lodged: [],
    ),
  ]
}

type AnswerRow {
  AnswerRow(
    reason: String,
    units: List(Int),
    inputs: List(Input),
    effects: List(List(Effect)),
  )
}

/// Each input applied in turn to the state the one before left, from the round `begin`
/// opens, the effects of each.
fn run(row row: AnswerRow) -> List(List(Effect)) {
  let heals = [
    {
      let assert [heal] = mind_over_body_heals()
        as "Mind Over Body's first phase holds the one heal 62019"
      heal
    },
  ]
  let #(state, _) =
    begun(
      state: strike.new(),
      selection: selection_of(units: row.units, heals:),
    )
  let #(_, taken) =
    list.fold(row.inputs, #(state, []), fn(so_far, input) {
      let #(state, taken) = so_far
      let #(state, effects) = case input {
        PlayerSays(cast_id:, phase:, unit_id:, outcome:, at_ms:) ->
          strike.player_answered(
            strike: state,
            answer: PlayerAnswered(
              key: strike_tell.Key(
                cast_id:,
                occasion: strike_tell.AtGo(phase:),
                unit_id:,
              ),
              outcome:,
            ),
            now: at(ms: at_ms),
          )
        CreatureLands(unit_id:, at_ms:) ->
          strike.answered(
            strike: state,
            answer: strike_tell.Answered(
              key: strike_tell.Key(
                cast_id: 5,
                occasion: strike_tell.AtGo(phase: 0),
                unit_id:,
              ),
              outcome: strike_tell.Landed(
                descriptions: [],
                controls: [],
                armor_removed: 0,
                gates_passed: [],
                stack: None,
              ),
            ),
            now: at(ms: at_ms),
          )
        TimerProcessed(at_ms:) ->
          strike.timer_fired(strike: state, now: at(ms: at_ms))
      }
      #(state, list.append(taken, [effects]))
    })
  taken
}

pub fn a_players_answer_fills_its_place_and_the_go_lists_the_player_with_what_it_applied_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      AnswerRow(
        "the heals landed close the round: the timer is cancelled and the go lists the player with the heals it applied",
        [],
        [says(outcome: HealsLanded([first_heal(), second_heal()]), at_ms: 1100)],
        [
          closed_with(in_area: [], struck: [
            player_hit(heals: [first_heal(), second_heal()]),
          ]),
        ],
      ),
      AnswerRow(
        "a dead player leaves its place: the go is still written and names no one",
        [],
        [says(outcome: PlayerDead, at_ms: 1100)],
        [closed_with(in_area: [], struck: [])],
      ),
      AnswerRow(
        "the player answers before the creature: the round waits for the creature, then lists the creature first, in selection order",
        [10],
        [
          says(outcome: HealsLanded([first_heal()]), at_ms: 1100),
          CreatureLands(unit_id: 10, at_ms: 1200),
        ],
        [
          [],
          closed_with(in_area: [10], struck: [
            creature_hit(),
            player_hit(heals: [first_heal()]),
          ]),
        ],
      ),
      AnswerRow(
        "a second answer for the same place is dropped and the first answer's heals stand",
        [10],
        [
          says(outcome: HealsLanded([first_heal()]), at_ms: 1100),
          says(outcome: HealsLanded([second_heal()]), at_ms: 1150),
          CreatureLands(unit_id: 10, at_ms: 1200),
        ],
        [
          [],
          [],
          closed_with(in_area: [10], struck: [
            creature_hit(),
            player_hit(heals: [first_heal()]),
          ]),
        ],
      ),
      AnswerRow(
        "an answer for another cast, another phase or another unit finds no place and is dropped: the player is left out when the timer is processed",
        [10],
        [
          PlayerSays(
            cast_id: 6,
            phase: 0,
            unit_id: 9,
            outcome: HealsLanded([first_heal()]),
            at_ms: 1100,
          ),
          PlayerSays(
            cast_id: 5,
            phase: 1,
            unit_id: 9,
            outcome: HealsLanded([first_heal()]),
            at_ms: 1100,
          ),
          PlayerSays(
            cast_id: 5,
            phase: 0,
            unit_id: 11,
            outcome: HealsLanded([first_heal()]),
            at_ms: 1100,
          ),
          CreatureLands(unit_id: 10, at_ms: 1200),
          TimerProcessed(at_ms: 2000),
        ],
        [
          [],
          [],
          [],
          [],
          [
            strike.Went(
              asked: go(primary_target: 9, spell4_id: mind_over_body),
              in_area: [10],
              struck: [creature_hit()],
              gates_passed: dict.new(),
              node_left_out: dict.new(),
              stack_lodged: [],
            ),
          ],
        ],
      ),
      AnswerRow(
        "a creature's answer under the player's unit finds no place that waits for a creature: it is dropped, and the timer leaves the player out",
        [],
        [
          CreatureLands(unit_id: 9, at_ms: 1100),
          TimerProcessed(at_ms: 2000),
        ],
        [
          [],
          [
            strike.Went(
              asked: go(primary_target: 9, spell4_id: mind_over_body),
              in_area: [],
              struck: [],
              gates_passed: dict.new(),
              node_left_out: dict.new(),
              stack_lodged: [],
            ),
          ],
        ],
      ),
      AnswerRow(
        "an answer processed at 2500, after the deadline of 2000 but before the timer is processed, is taken and listed: the round closes by processing its timer, not by the clock",
        [],
        [says(outcome: HealsLanded([first_heal()]), at_ms: 2500)],
        [closed_with(in_area: [], struck: [player_hit(heals: [first_heal()])])],
      ),
      AnswerRow(
        "an answer processed after the timer closed the round is dropped and the go lists no player",
        [],
        [
          TimerProcessed(at_ms: 2000),
          says(outcome: HealsLanded([first_heal()]), at_ms: 2100),
        ],
        [
          [
            strike.Went(
              asked: go(primary_target: 9, spell4_id: mind_over_body),
              in_area: [],
              struck: [],
              gates_passed: dict.new(),
              node_left_out: dict.new(),
              stack_lodged: [],
            ),
          ],
          [],
        ],
      ),
    ],
    fn(row) {
      let observed = run(row:)
      // The timer's effects that start with the go are not part of what an input does, so
      // the rows list only what each input's step carries.
      assert observed == row.effects as row.reason
    },
  )
}

// ---- a tick of a periodic heal on a player ----

/// Bolster's heal row (Spell4Effects 80077: type 10, targetFlags 2, tickTime 1000,
/// parameters 13 x 0.1977 and 10 x 10.54, `table_rows -- Spell4Effects 80077`) as the
/// tick of cast 5's first go asks for it, `tick` being the tick, for the unit 9.
fn heal_tick_asked(
  effect_id effect_id: Int,
  tick tick: Int,
  unit_id unit_id: Int,
) -> cast_state.TickAsked {
  cast_state.TickAsked(
    cast_id: 5,
    spell4_id: Spell4Id(32_821),
    effect_id: Spell4EffectsId(effect_id),
    unit_id:,
    life: 0,
    go: 1,
    tick:,
    what: cast_state.TellHeal(
      vital: effect_kind.Health,
      formula: damage.Formula(multiplier: 1.0, base: 0.0, parameters: [
        damage.Parameter(kind: 13, value: 0.1977),
        damage.Parameter(kind: 10, value: 10.54),
        damage.Parameter(kind: 0, value: 0.0),
        damage.Parameter(kind: 0, value: 0.0),
      ]),
      passed_in: None,
    ),
  )
}

/// A tick of the heal begun at `now_ms` for this caster, whose one seed word is the
/// `missing_word`: no tick of it is critical.
fn heal_tick_begun(
  state state: strike.State,
  asked asked: cast_state.TickAsked,
  attacker attacker: Attacker,
  now_ms now_ms: Int,
) -> #(strike.State, List(Effect)) {
  heal_tick_rolling(
    state:,
    asked:,
    attacker:,
    now_ms:,
    word: strike_support.missing_word,
  )
}

/// The same for the seed word `word`, the one the connection draws for the tick.
fn heal_tick_rolling(
  state state: strike.State,
  asked asked: cast_state.TickAsked,
  attacker attacker: Attacker,
  now_ms now_ms: Int,
  word word: Int,
) -> #(strike.State, List(Effect)) {
  strike.begin_tick(
    strike: state,
    asked:,
    attacker:,
    formulas: rating_support.formulas(),
    entropy: <<word:size(32), strike_support.missing_word:size(32)>>,
    now: at(ms: now_ms),
  )
}

/// The strike the caster's connection 2 in its first stay tells the player 9 for tick
/// `tick` of the row `effect_id`, in cast 5's first go, with this outgoing multiplier and
/// this amount.
fn tick_strike_of(
  effect_id effect_id: Int,
  tick tick: Int,
  outgoing outgoing: Float,
  amount amount: Int,
  critical critical: Bool,
) -> strike_tell.PlayerStrike {
  strike_tell.PlayerStrike(
    key: strike_tell.Key(
      cast_id: 5,
      occasion: strike_tell.AtTick(
        effect_id: Spell4EffectsId(effect_id),
        go: 1,
        tick:,
      ),
      unit_id: 9,
    ),
    from: map_support.address(number: 2),
    outgoing:,
    heals: [
      strike_tell.HealTell(
        effect_id: Spell4EffectsId(effect_id),
        vital: effect_kind.Health,
        amount:,
        critical:,
        delay_ms: 0,
        extra: None,
      ),
    ],
  )
}

pub fn a_heal_tick_on_a_player_in_sight_tells_its_connection_the_row_with_the_amount_of_that_tick_test() -> Nil {
  use <- owned_test.run(60_000)
  // Bolster's row at level 5: round(0.1977 x 100) + 10.54 x 5 = 20 + 52.7 = 72.7, which is
  // 73 (the stat part is rounded alone, `0x140565600`; Support Power is a quarter of the
  // 400 Support Rating); at 800 Support Rating the power is 200: 40 + 52.7 = 92.7, which is 93.
  let tick_one = heal_tick_asked(effect_id: 80_077, tick: 1, unit_id: 9)
  let tick_two = heal_tick_asked(effect_id: 80_077, tick: 2, unit_id: 9)
  let second_row = heal_tick_asked(effect_id: 80_078, tick: 1, unit_id: 9)
  let sees = [ally(unit_id: 9)]
  // Each row is the tells of its begun ticks, in order, and the timers its steps start.
  list.each(
    [
      #(
        "one tick: one tell of the row 80077 for its go and tick, the caster's stay and outgoing 1.25 and the amount 73, a 1000 ms timer, and no strike of a creature",
        healer(sight: sees),
        [tick_one],
        [
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: tick_strike_of(
              effect_id: 80_077,
              tick: 1,
              outgoing: 1.25,
              amount: 73,
              critical: False,
            ),
          ),
          Started(after_ms: 1000),
        ],
      ),
      #(
        "the caster's Support Rating is 800 at the tick: the tell carries 93, the amount of that tick and not of the go",
        healer_with(sight: sees, support_rating: 800.0, outgoing: 1.25),
        [tick_one],
        [
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: tick_strike_of(
              effect_id: 80_077,
              tick: 1,
              outgoing: 1.25,
              amount: 93,
              critical: False,
            ),
          ),
          Started(after_ms: 1000),
        ],
      ),
      #(
        "the caster's outgoing multiplier is 1.5 at the tick: the tell carries 1.5",
        healer_with(sight: sees, support_rating: 400.0, outgoing: 1.5),
        [tick_one],
        [
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: tick_strike_of(
              effect_id: 80_077,
              tick: 1,
              outgoing: 1.5,
              amount: 73,
              critical: False,
            ),
          ),
          Started(after_ms: 1000),
        ],
      ),
      #(
        "two rows due together are two tells, each keyed by its own row, and the timer is started once",
        healer(sight: sees),
        [tick_one, second_row],
        [
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: tick_strike_of(
              effect_id: 80_077,
              tick: 1,
              outgoing: 1.25,
              amount: 73,
              critical: False,
            ),
          ),
          Started(after_ms: 1000),
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: tick_strike_of(
              effect_id: 80_078,
              tick: 1,
              outgoing: 1.25,
              amount: 73,
              critical: False,
            ),
          ),
        ],
      ),
      #(
        "the second tick of the schedule is its own tell, keyed by its tick",
        healer(sight: sees),
        [tick_two],
        [
          ToldPlayer(
            address: ally(unit_id: 9),
            strike: tick_strike_of(
              effect_id: 80_077,
              tick: 2,
              outgoing: 1.25,
              amount: 73,
              critical: False,
            ),
          ),
          Started(after_ms: 1000),
        ],
      ),
    ],
    fn(row) {
      let #(reason, attacker, asks, expected) = row
      let #(_, effects) =
        list.fold(asks, #(strike.new(), []), fn(so_far, asked) {
          let #(state, effects) = so_far
          let #(state, more) =
            heal_tick_begun(state:, asked:, attacker:, now_ms: 2000)
          #(state, list.append(effects, more))
        })
      assert told(effects:) == expected as reason
    },
  )
  assert strike.tick_entropy_needed(asked: tick_one) == 8
    as "a heal tick draws two 4-byte words: the critical and multi-heal rolls of its row"
}

pub fn a_heal_tick_told_to_a_player_rolls_one_word_per_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // A tick tells one row, so it draws the critical and multi-heal words of that row (the
  // caster's own heal tick draws both too, `cast_tick.heal_rolls_needed`): critical when the
  // first word's roll
  // is below the caster's chance 0.25, 73 x 1.5 = 109.5 is 110 (half away from zero).
  let tick_one = heal_tick_asked(effect_id: 80_077, tick: 1, unit_id: 9)
  let second_row = heal_tick_asked(effect_id: 80_078, tick: 1, unit_id: 9)
  assert strike.tick_entropy_needed(asked: tick_one) == 8
    && strike.tick_entropy_needed(asked: second_row) == 8
    as "each row of a tick takes words of its own"
  let attacker = critical_healer(sight: [ally(unit_id: 9)], chance: 0.25)
  let told_by = fn(asked, word) {
    let #(_, effects) =
      heal_tick_rolling(
        state: strike.new(),
        asked:,
        attacker:,
        now_ms: 2000,
        word:,
      )
    told(effects:)
  }
  let strike_of = fn(effect_id, amount, critical) {
    [
      ToldPlayer(
        address: ally(unit_id: 9),
        strike: tick_strike_of(
          effect_id:,
          tick: 1,
          outgoing: 1.25,
          amount:,
          critical:,
        ),
      ),
      Started(after_ms: 1000),
    ]
  }
  assert told_by(tick_one, below_a_quarter) == strike_of(80_077, 110, True)
    as "a roll below the chance: the row is critical, 110"
  assert told_by(tick_one, a_quarter) == strike_of(80_077, 73, False)
    as "a roll equal to the chance: a plain 73"
  assert told_by(tick_one, strike_support.missing_word)
    == strike_of(80_077, 73, False)
    as "a roll far above: a plain 73"
  assert told_by(second_row, below_a_quarter) == strike_of(80_078, 110, True)
    as "the second row of a tick takes its own word and is critical on it"
}

pub fn a_player_gone_dead_before_a_critical_heal_lands_leaves_its_place_empty_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) =
    begun_rolling(
      selection: selection_of(units: [], heals: [health_row()]),
      attacker: critical_healer(sight: [ally(unit_id: 9)], chance: 0.25),
      prefix: 0,
      words: [below_a_quarter],
    )
  assert told(effects:)
    == [
      ToldPlayer(
        address: ally(unit_id: 9),
        strike: told_rows(unit_id: 9, rows: [
          told_row(
            index: 0,
            vital: effect_kind.Health,
            amount: 182,
            critical: True,
          ),
        ]),
      ),
      Started(after_ms: 1000),
    ]
    as "the player is told a critical heal"
  let #(_, closed) =
    strike.player_answered(
      strike: state,
      answer: PlayerAnswered(
        key: strike_tell.Key(
          cast_id: 5,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id: 9,
        ),
        outcome: PlayerDead,
      ),
      now: at(ms: 1100),
    )
  assert closed == closed_with(in_area: [], struck: [])
    as "a player that died before it applied the heal answers PlayerDead: the go lists no one and so no critical description"
}

pub fn a_late_answer_to_a_critical_heal_is_dropped_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) =
    begun_rolling(
      selection: selection_of(units: [], heals: [health_row()]),
      attacker: critical_healer(sight: [ally(unit_id: 9)], chance: 0.25),
      prefix: 0,
      words: [below_a_quarter],
    )
  assert told(effects:)
    == [
      ToldPlayer(
        address: ally(unit_id: 9),
        strike: told_rows(unit_id: 9, rows: [
          told_row(
            index: 0,
            vital: effect_kind.Health,
            amount: 182,
            critical: True,
          ),
        ]),
      ),
      Started(after_ms: 1000),
    ]
    as "the player is told a critical heal"
  let #(state, closing) = strike.timer_fired(strike: state, now: at(ms: 2000))
  assert closing
    == [
      strike.Went(
        asked: go(primary_target: 9, spell4_id: mind_over_body),
        in_area: [],
        struck: [],
        gates_passed: dict.new(),
        node_left_out: dict.new(),
        stack_lodged: [],
      ),
    ]
    as "the 1000 ms deadline closes the round with the player left out"
  let #(_, late) =
    strike.player_answered(
      strike: state,
      answer: PlayerAnswered(
        key: strike_tell.Key(
          cast_id: 5,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id: 9,
        ),
        outcome: HealsLanded([
          HealLanded(
            effect_id: Spell4EffectsId(62_019),
            vital: effect_kind.Health,
            split: Split(amount: 182, shield: 0, health: 100, overheal: 82),
            critical: True,
            extra: None,
          ),
        ]),
      ),
      now: at(ms: 2100),
    )
  assert late == [] as "an answer after the round closed changes nothing"
}

/// The first heal tick begun for the player 9 in sight, with its round open at 2000 ms.
fn heal_tick_open(
  sight sight: List(PlayerAddress),
) -> #(strike.State, List(Effect)) {
  heal_tick_begun(
    state: strike.new(),
    asked: heal_tick_asked(effect_id: 80_077, tick: 1, unit_id: 9),
    attacker: healer(sight:),
    now_ms: 2000,
  )
}

fn applied_heal() -> strike_tell.HealLanded {
  HealLanded(
    effect_id: Spell4EffectsId(80_077),
    vital: effect_kind.Health,
    split: Split(amount: 73, shield: 0, health: 60, overheal: 13),
    critical: False,
    extra: None,
  )
}

/// The tick answer of the player 9 for tick 1 of the row 80077 in the first go.
fn tick_answer(outcome outcome: PlayerOutcome) -> PlayerAnswered {
  PlayerAnswered(
    key: strike_tell.Key(
      cast_id: 5,
      occasion: strike_tell.AtTick(
        effect_id: Spell4EffectsId(80_077),
        go: 1,
        tick: 1,
      ),
      unit_id: 9,
    ),
    outcome:,
  )
}

pub fn a_players_answer_to_a_heal_tick_closes_the_tick_round_and_a_player_gone_dead_or_silent_leaves_it_empty_test() -> Nil {
  use <- owned_test.run(60_000)
  let asked = heal_tick_asked(effect_id: 80_077, tick: 1, unit_id: 9)
  let healed =
    Some(
      cast_state.Hit(
        unit_id: 9,
        unit: cast_state.HitOtherPlayer(heals: [applied_heal()]),
        descriptions: [],
        controls: [],
        armor_removed: 0,
        ticking: [],
      ),
    )
  let #(state, begun) = heal_tick_open(sight: [ally(unit_id: 9)])
  assert told(effects: begun)
    == [
      ToldPlayer(
        address: ally(unit_id: 9),
        strike: tick_strike_of(
          effect_id: 80_077,
          tick: 1,
          outgoing: 1.25,
          amount: 73,
          critical: False,
        ),
      ),
      Started(after_ms: 1000),
    ]
    as "the tick's round waits for the ally with one 1000 ms deadline"
  let #(_, answered) =
    strike.player_answered(
      strike: state,
      answer: tick_answer(outcome: HealsLanded([applied_heal()])),
      now: at(ms: 2100),
    )
  assert answered
    == [
      strike.CancelTimer(timer: strike.strike_timer),
      strike.Ticked(asked:, struck: healed),
    ]
    as "the ally's HealsLanded fills the place and closes the round with the ally's hit and the heals it applied"
  let #(_, dead) =
    strike.player_answered(
      strike: state,
      answer: tick_answer(outcome: PlayerDead),
      now: at(ms: 2100),
    )
  assert strike_support.ticks_closed(effects: dead) == [#(asked, None)]
    as "a dead ally leaves the round empty"
  let #(_, silent) = strike.timer_fired(strike: state, now: at(ms: 3000))
  assert strike_support.ticks_closed(effects: silent) == [#(asked, None)]
    as "no answer by the 1 s deadline leaves the round empty"
  let #(_, late) =
    strike.player_answered(
      strike: state,
      answer: tick_answer(outcome: HealsLanded([applied_heal()])),
      now: at(ms: 3500),
    )
  assert strike_support.ticks_closed(effects: late) == [#(asked, healed)]
    as "an answer taken before the timer is processed is listed, whatever the clock says"
  let #(closed, _) = strike.timer_fired(strike: state, now: at(ms: 3000))
  let #(_, after) =
    strike.player_answered(
      strike: closed,
      answer: tick_answer(outcome: HealsLanded([applied_heal()])),
      now: at(ms: 3100),
    )
  assert after == [] as "an answer after the round closed is dropped"
  let #(_, gone) = heal_tick_open(sight: [])
  assert told(effects: gone) == []
    as "an ally no longer in the caster's picture at the tick is told nothing and no timer is started"
  assert strike_support.ticks_closed(effects: gone) == [#(asked, None)]
    as "and its round closes at once with nobody"
  assert list.map(strike_support.lines_logged(effects: gone), fn(line) {
      line.0
    })
    == [step.LogDebug]
    as "with one debug line"
}

/// Spell4 39252, the Return of False Retreat, finds the caster's allies in 100 m (Spell4AoeTargetConstraints
/// 269: 360 degrees, 25 targets, nearest), and its Spell4Base 23592 names TargetGroup 4324, which
/// holds Creature2 35444, the marker that 39246's SummonPet row 85571 makes. A Friendly player
/// in sight is no member, so the area finds nobody and Proxy row 85598 (targetFlags 4) starts
/// 39254 on no unit. A player's area does not look among summons, which is the gap.
pub fn the_return_of_false_retreat_finds_no_friendly_player_for_its_area_names_the_decoy_group_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let return = 39_252
  let areas = spell_area.areas(tables: client_tables.shared())
  let assert Ok(area) = spell_area.of_spell(areas:, spell4_id: Spell4Id(return))
    as "the Return is in the areas"
  assert area.finds_allies
    as "the Return finds allies, as a beneficial spell with no foe row"
  assert area.aoe_group == Some(4324)
    as "Spell4Base 23592 names TargetGroup 4324 in targetGroupIdAoeGroup, so the area keeps only its units"
  let selection =
    strike.select(
      asked: go(primary_target: 7, spell4_id: return),
      attacker: healer(sight: [ally(unit_id: 9)]),
      picture: dict.from_list([#(9, player_at(x: 0.0, z: -20.0))]),
      areas:,
      now_ms: 1000,
    )
  assert selection.players == []
    as "the player 9 is Friendly, in sight and 20 m away, inside the 100 m area, but in no TargetGroup 4324"
  assert selection.area == [] as "and the area holds no unit"
}

// ---- Voidspring: a field whose heal orders its allies by lowest health ----

/// Voidspring's field (Spell4 39261, area row 653: targetSelection 4, 10 targets, 0 to 10 m,
/// 360 degrees) as the client's tables build it, struck at its go on the caster (unit 7,
/// where a Proxy of primary target puts the field when no unit is named) with the units
/// `units` in the picture and `sight` in the caster's sight.
fn voidspring_selected(
  units units: List(#(Int, shown.Shown)),
  sight sight: List(Int),
) -> Selection {
  strike.select(
    asked: go(primary_target: 7, spell4_id: voidspring_field),
    attacker: healer(sight: list.map(sight, fn(unit_id) { ally(unit_id:) })),
    picture: dict.from_list(units),
    areas: spell_area.areas(tables: client_tables.shared()),
    now_ms: 1000,
  )
}

const voidspring_field = 39_261

/// Twelve allies 1 m to 12 m ahead of the caster, the one `n` m ahead holding `n x 100`
/// health less than `full_health`, except the one 11 m ahead, who holds the least (100) and
/// stands outside the 10 m. Each ally's maximum health is its health plus `(13 - n) x 100`,
/// so the nearest misses the most: an order by health missing is the reverse of the order by
/// health held.
fn twelve_allies() -> List(#(Int, shown.Shown)) {
  list.map(
    int.range(from: 1, to: 13, with: [], run: fn(all, n) { [n, ..all] })
      |> list.reverse,
    fn(n) {
      let missing = case n {
        11 -> 4900
        _ -> n * 100
      }
      let assert shown.ShownPlayer(state:) =
        hurt_at(x: 0.0, z: int.to_float(-n), missing:)
        as "`hurt_at` is a shown player"
      #(
        30 + n,
        shown.ShownPlayer(
          state: player_state.PlayerState(
            ..state,
            maximum_health: state.health + { 13 - n } * 100,
          ),
        ),
      )
    },
  )
}

fn unit_ids_of(selection selection: Selection) -> List(Int) {
  list.map(selection.players, fn(address) { address.unit_id })
}

/// A go of Voidspring's field selects the 10 units holding the least health inside the
/// 10 m, the one holding the least first, its caster among them (its target mechanic counts
/// it, flags bit 0x20, `target_mechanic.counts_caster`): of the 12 allies of `twelve_allies`, the ally 40
/// (10 m, 4000 health) is first after the caster, the ally 31 (1 m, 4900 health, and the most
/// missing) finds no place left, and the allies 41 and 42 are outside the range. The area row 653 holds targetCount 10 and targetSelection 4,
/// LowestAbsoluteHealth; Voidspring's text 317805 says "most injured allies"; the client
/// applies no order, so reading the lowest health held is a guess marked in `area`.
pub fn voidspring_pulse_heals_the_most_injured_allies_in_range_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let allies = twelve_allies()
  let sight = list.map(allies, fn(entry) { entry.0 })
  let selection = voidspring_selected(units: allies, sight:)
  assert unit_ids_of(selection:) == [7, 40, 39, 38, 37, 36, 35, 34, 33, 32]
    as "the caster, counted by the field's mechanic and holding the least, then the 9 allies inside 10 m holding the least, not the ones missing the most, and none 11 m or 12 m away"
  assert selection.units == [] as "no creature is struck by a heal field"
}

/// A foe creature 3 m from the caster, inside the field's 10 m, is not selected: the field
/// heals allies and strikes no foe.
pub fn voidspring_field_heals_no_foe_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let ally = #(31, hurt_at(x: 0.0, z: -2.0, missing: 800))
  let foe =
    strike_support.creature_at(
      x: 0.0,
      z: -3.0,
      alive: True,
      attackable: Attackable(exile: True, dominion: True),
    )
  let selection = voidspring_selected(units: [ally, #(20, foe)], sight: [31])
  assert unit_ids_of(selection:) == [7, 31]
    as "the caster and the ally are selected"
  assert selection.units == []
    as "the foe creature 20, 3 m away, is not selected"
  assert selection.area == [7, 31]
    as "the field's area holds the caster and the ally, not the foe 20"
}

/// With no ally in range the field selects its caster alone, which it counts.
pub fn voidspring_with_no_ally_in_range_heals_its_caster_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let near = [#(31, hurt_at(x: 0.0, z: -5.0, missing: 900))]
  assert unit_ids_of(selection: voidspring_selected(units: near, sight: [31]))
    == [7, 31]
    as "the control: an ally 5 m away is selected, so the answers below are the range's"
  let far = [#(31, hurt_at(x: 0.0, z: -14.0, missing: 900))]
  let selection = voidspring_selected(units: far, sight: [31])
  assert unit_ids_of(selection:) == [7]
    as "an ally 14 m away is outside the 10 m, so no ally is selected"
  assert selection.units == [] as "and no unit is struck"
  let alone = voidspring_selected(units: [], sight: [])
  assert unit_ids_of(selection: alone) == [7]
    as "with nobody in the picture it selects its caster"
}

/// An ally the caster has not in its sight is skipped, whatever its health: the sight holds
/// the players the caster can see, and a heal is told only to a player of it. The ally 31
/// (2 m, missing 900) is not in the sight and the ally 32 (4 m, missing 100) is.
pub fn voidspring_pulse_of_a_remote_ally_the_caster_cannot_see_is_skipped_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let allies = [
    #(31, hurt_at(x: 0.0, z: -2.0, missing: 900)),
    #(32, hurt_at(x: 0.0, z: -4.0, missing: 100)),
  ]
  let selection = voidspring_selected(units: allies, sight: [32])
  assert unit_ids_of(selection:) == [7, 32]
    as "of the allies, only the one in the caster's sight is selected"
}

// ---- an item's spell whose child has an area ----

/// Item2 74102 casts Spell4 79973 on its user, whose Proxy starts the child 79974 on the user:
/// the child's heal row 211195 aims at the area alone (targetFlags 4), and its area row 509
/// takes up to 5 allies within 20 m by lowest health. A user missing 1000 health and an ally
/// 4 m away missing 900 are each healed, the ally by a tell and the user in the go: the areas the load builds hold the children of
/// the item spells that are played, as they hold those of the abilities.
pub fn an_items_child_with_an_area_heals_its_hurt_user_and_a_hurt_ally_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert shortcut_spell.PlayedOnUser(..) =
    shortcut_spell.item_spell_of(
      shortcuts: shortcut_spell.shortcuts(tables:),
      spell4_id: 79_973,
    )
    as "item 74102's use is played"
  let user = healer(sight: [ally(unit_id: 31)])
  let selection =
    strike.select(
      asked: go(primary_target: 7, spell4_id: 79_974),
      attacker: strike.Attacker(
        ..user,
        vitals: damage.Vitals(
          health: player_state_support.full_health - 1000,
          max_health: player_state_support.full_health,
          shield: 0,
          max_shield: 0,
        ),
      ),
      picture: dict.from_list([#(31, hurt_at(x: 0.0, z: -4.0, missing: 900))]),
      areas: spell_area.areas(tables:),
      now_ms: 1000,
    )
  assert unit_ids_of(selection:) == [7, 31]
    as "the user, who holds the least health, and the ally are selected"
  let #(state, effects) = begun(state: strike.new(), selection:)
  let assert [ToldPlayer(address:, strike: sent), Started(..)] = told(effects:)
    as "one player is told a strike, and the round waits for its answer"
  assert address == ally(unit_id: 31) as "the ally is told"
  assert list.any(sent.heals, fn(heal) {
    heal.vital == effect_kind.Health && heal.amount > 0
  })
    as "the ally is told a heal of health"
  let #(_, closing) =
    strike.player_answered(
      strike: state,
      answer: PlayerAnswered(
        key: sent.key,
        outcome: HealsLanded([first_heal()]),
      ),
      now: at(ms: 1100),
    )
  let assert Ok(struck) =
    list.find_map(closing, fn(effect) {
      case effect {
        strike.Went(struck:, ..) -> Ok(struck)
        _ -> Error(Nil)
      }
    })
    as "the ally's answer closes the go"
  assert list.filter_map(struck, fn(entry) {
      case entry {
        cast_state.Hit(unit_id:, unit: cast_state.HitCaster(heals:), ..) ->
          Ok(#(unit_id, heals))
        _ -> Error(Nil)
      }
    })
    == [#(7, [Spell4EffectsId(211_195)])]
    as "the go lists the user as hit by the heal row 211195, which its own cast applies"
}

/// The player of the picture at (`x`, `z`), `missing` health of its maximum, in the group
/// `group_id`.
fn member_at(
  x x: Float,
  z z: Float,
  missing missing: Int,
  group_id group_id: Int,
) -> shown.Shown {
  let assert shown.ShownPlayer(state:) = hurt_at(x:, z:, missing:)
    as "`hurt_at` is a shown player"
  shown.ShownPlayer(state: player_state.PlayerState(..state, group_id:))
}

/// The same player dead.
fn dead_member_at(x x: Float, z z: Float) -> shown.Shown {
  let assert shown.ShownPlayer(state:) =
    member_at(x:, z:, missing: 100, group_id: 7)
    as "`member_at` is a shown player"
  shown.ShownPlayer(state: player_state.PlayerState(..state, alive: False))
}

pub fn a_party_only_area_picks_group_players_in_range_test() -> Nil {
  use <- owned_test.run(60_000)
  // Emission's heal row aimed at the area alone, the caster counted, its valid targets
  // made bit 16 (the caster's party only), ordered by missing health.
  let areas =
    party_only(
      counting_the_caster(emission_by_health_at_the_area_alone(count: 10)),
    )
  list.each(
    [
      #(
        "in a group: the caster and the member in range",
        7,
        [
          #(32, member_at(x: 0.0, z: -4.0, missing: 900, group_id: 7)),
          #(33, member_at(x: 0.0, z: -5.0, missing: 4000, group_id: 8)),
          #(34, member_at(x: 0.0, z: -6.0, missing: 4000, group_id: 0)),
          #(35, dead_member_at(x: 0.0, z: -7.0)),
          #(36, member_at(x: 0.0, z: 8.0, missing: 4000, group_id: 7)),
        ],
        [32, 7],
      ),
      #(
        "in no group: the caster alone, a player in no group being no member",
        0,
        [
          #(32, member_at(x: 0.0, z: -4.0, missing: 900, group_id: 7)),
          #(34, member_at(x: 0.0, z: -6.0, missing: 4000, group_id: 0)),
        ],
        [7],
      ),
    ],
    fn(row) {
      let #(reason, group_id, picture, expected) = row
      let selection =
        selected_in_group(
          group_id:,
          areas:,
          spell4_id: 58_841,
          primary_target: 7,
          caster_missing: 500,
          picture:,
        )
      assert #(reason, selection.area) == #(reason, expected)
      assert unit_ids_of(selection:) == expected as reason
    },
  )
}

/// Flag 0x20 of a spell's target mechanics (`Spell4TargetMechanics.flags.0x20`): the client
/// passes over the caster at an area missile unless it is set. That the caster is one of the
/// area's units exactly when it is set is the server's reading of the rows, a guess that the
/// gadgets' texts bear out (681917 for Domain of Clout's: "your Assault Rating").
pub fn an_area_counts_its_caster_by_flag_0x20_of_its_mechanics_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let areas = spell_area.areas(tables: client_tables.shared())
  list.each(
    [
      #("Defense Grid's aura", 54_475, 1),
      #("Triage", 29_888, 1),
      #("Energy Auger's ally field", 82_830, 1),
      #("Domain of Clout", 79_979, 1),
      #("Mending Banner", 33_345, 1),
      #("Mending Banner tier 5", 54_421, 1),
      #("Extricate", 42_241, 0),
      #("Shield Surge's shield", 30_356, 0),
      #("Mending Banner's child", 54_497, 0),
      #("Spell Surge's heal, whose row names the caster too", 57_340, 1),
      #(
        "Dual Shock's heal at tier 9, whose rows name the caster beside its 4 allies",
        52_075,
        0,
      ),
    ],
    fn(row) {
      let #(why, spell4_id, counted) = row
      let selection =
        selected_around(
          areas:,
          spell4_id:,
          primary_target: 7,
          caster_missing: 500,
          picture: [],
        )
      assert list.count(selection.area, fn(unit_id) { unit_id == 7 }) == counted
        as why
    },
  )
}

/// The heals of the area that wait (Spell4Effects delayTime 10, 300 or 500 ms) are read
/// for each ally the area selects, as the client's texts say of the party or the allies
/// (199223, 361495, 312296).
pub fn a_delayed_heal_at_the_area_is_read_for_each_ally_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let areas = spell_area.areas(tables: client_tables.shared())
  let assert shown.ShownPlayer(state:) = hurt_at(x: 0.0, z: -1.0, missing: 1000)
    as "`hurt_at` is a shown player"
  let ally_of_the_party =
    shown.ShownPlayer(state: player_state.PlayerState(..state, group_id: 1))
  list.each(
    [
      #("Shield Surge, row 55294 after 10 ms", 30_356, 55_294),
      #("Antidote, row 92937 after 300 ms", 41_420, 92_937),
      #("Purify, row 85858 after 300 ms", 38_881, 85_858),
      #("Barrier, row 94870 after 10 ms", 41_369, 94_870),
      #("Triage's shield, row 174070 after 10 ms", 29_888, 174_070),
      #("Extricate, row 95642 after 500 ms", 42_241, 95_642),
      #("Emergency Reserves tier 5, row 117307 after 10 ms", 49_519, 117_307),
    ],
    fn(row) {
      let #(why, spell4_id, effect_id) = row
      let selection =
        selected_in_group(
          group_id: 1,
          areas:,
          spell4_id:,
          primary_target: 7,
          caster_missing: 0,
          picture: [#(31, ally_of_the_party)],
        )
      assert list.map(selection.players, fn(address) { address.unit_id })
        |> list.contains(31)
        as { why <> ": the ally is selected" }
      assert list.any(selection.heals, fn(heal) {
        heal.effect_id == Spell4EffectsId(effect_id)
      })
        as { why <> ": the delayed row is told" }
    },
  )
}

/// The healer whose multi-heals are its level's base, 5 percent by 0.3 (the player's base
/// properties 154 and 112), with the critical chance 0.25.
/// `critical_healer` with the multi-heal chance and size of a player's base properties, 0.05
/// (`UnitProperty2` 154) and 0.3 (112), which an unfitted unit's properties hold as 0.
fn multi_healer() -> Attacker {
  let base = critical_healer(sight: [ally(unit_id: 9)], chance: 0.25)
  let with_property = fn(properties, property, flat, effect_id) {
    properties_support.with_modifier(
      properties:,
      source: cast_support.source_of(cast_id: 163, effect_id:),
      modifier: unit_properties.Change(
        property:,
        mode: 1,
        multiplier: 0.0,
        flat:,
        per_level: 0.0,
      ),
    )
  }
  strike.Attacker(
    ..base,
    properties: base.properties
      |> with_property(unit_properties.base_multi_hit_chance, 0.05, 1903)
      |> with_property(unit_properties.base_multi_hit_amount, 0.3, 1904),
  )
}

/// A row told as `told_row` with the extra heal of a multi-heal.
fn multi_row(
  index index: Int,
  vital vital: effect_kind.Vital,
  amount amount: Int,
  critical critical: Bool,
  extra extra: Int,
) -> strike_tell.HealTell {
  strike_tell.HealTell(
    ..told_row(index:, vital:, amount:, critical:),
    extra: Some(extra),
  )
}

pub fn a_heal_told_to_a_player_carries_the_extra_heal_its_multi_roll_gives_test() -> Nil {
  use <- owned_test.run(60_000)
  // Size 0.3 of the amount before any critical: round(0.3 x 121) = 36. The words of a go
  // of one health row and one player are its critical roll, then its multi-heal roll.
  let selection = selection_of(units: [], heals: [health_row()])
  let miss = strike_support.missing_word
  list.each(
    [
      #(
        "a multi roll of 0 adds the extra heal",
        [miss, 0],
        multi_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 121,
          critical: False,
          extra: 36,
        ),
      ),
      #(
        "a critical heal's extra is of the amount before the critical",
        [0, 0],
        multi_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 182,
          critical: True,
          extra: 36,
        ),
      ),
      #(
        "a multi roll above the chance adds none",
        [miss, miss],
        told_row(
          index: 0,
          vital: effect_kind.Health,
          amount: 121,
          critical: False,
        ),
      ),
    ],
    fn(row) {
      let #(why, words, expected) = row
      assert told_to_the_ally(selection:, attacker: multi_healer(), words:)
        == [expected]
        as why
    },
  )
}

pub fn the_multi_heal_word_moves_no_older_roll_test() -> Nil {
  use <- owned_test.run(60_000)
  let miss = strike_support.missing_word
  let attacker = multi_healer()
  // A go of a health row and a shield row: the health row's critical word, then a
  // multi-heal word for each row.
  let selection = selection_of(units: [], heals: [health_row(), shield_row()])
  assert strike.entropy_needed(
      selection:,
      caster: strike_support.caster_unit_id,
    )
    == 12
  assert told_to_the_ally(selection:, attacker:, words: [0, miss, 0])
    == [
      told_row(index: 0, vital: effect_kind.Health, amount: 182, critical: True),
      strike_tell.HealTell(
        effect_id: Spell4EffectsId(62_020),
        vital: effect_kind.Shield,
        amount: 50,
        critical: False,
        delay_ms: 0,
        extra: Some(15),
      ),
    ]
    as "the first word is still the health row's critical roll, and the third the shield row's multi-heal roll"
  // A tick: the critical word, then the multi-heal word; a shield tick has the second
  // alone.
  let asked = heal_tick_asked(effect_id: 80_077, tick: 1, unit_id: 9)
  assert strike.tick_entropy_needed(asked:) == 8
  assert strike.tick_entropy_needed(
      asked: cast_state.TickAsked(
        ..asked,
        what: cast_state.TellHeal(
          vital: effect_kind.Shield,
          formula: damage.Formula(multiplier: 1.0, base: 50.0, parameters: []),
          passed_in: None,
        ),
      ),
    )
    == 4
  // The caster's own heals: every critical word comes before the first multi-heal word.
  let word = fn(n) { n * 0x10000000 }
  let fraction = fn(n) { Some(int.to_float(n) /. 16.0) }
  assert hit.heal_draw_bytes(count: 2) == 16
  assert hit.heal_draws_of(bytes: <<
      word(1):size(32),
      word(2):size(32),
      word(3):size(32),
      word(4):size(32),
    >>)
    == [
      hit.HealDraw(critical: fraction(1), multi: fraction(3)),
      hit.HealDraw(critical: fraction(2), multi: fraction(4)),
    ]
}
