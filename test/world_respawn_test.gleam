//// A creature that expired and the next life its map starts, in a running world: real
//// maps, creatures and registry on a driven clock, with plain processes for the players'
//// connections. Expected values come from these places.
//// - The Design of run A (issue 1410), 4.1: the creature's corpse timer removes its unit
////   (0x355), tells its map it expired and stops; the map starts the next life under the
////   same unit id, which the viewer is shown created again (0x262), so the client sees the
////   removal and then the creation of the same unit (`death.creature_respawn`).
//// - The creature registry (`creature_registry`): an address is one creature process in
////   one run, so a tell addressed to the life that ended finds no creature.
//// - A creature's life is the number of the watch its map opened on it: the first player's
////   connection takes watch 1, so the first creature a player sees has life 2.
//// - The Virtual Defense Dagun (Creature2 73465) is hostile to the tests' Dominion players
////   and the aggro range is 10 units (migration 0010): a ready player within it is aggroed
////   by a creature that starts.

