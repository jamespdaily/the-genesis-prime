-- The units of the bonus goals of the expedition Fragment Zero (world 3180): cargo crates
-- (Creature2 67965), the two recordings (67967, 67968), the three Facility Defense Control
-- Panels (68856) and the Xenobite eggs (68811 small, 68812 large).
--
-- Every row: faction is its Creature2 row's factionId, display the entry of its display
-- group. Guess: it faces rotation 0. Guess: its area is that of the nearest WorldLocation2
-- row of its world whose worldZoneId is a WorldZone row. y is the floor of the client's
-- files that a walk from the arrival place WorldLocation2 48725 reaches
-- (scripts/data/stored_floors.py, test/fixture/stored_floors.tsv); on the surface it is the
-- floor nearest the ground, and in a wing one under it.
--
-- The crates (`retail_record`): Jabbithole's sightings of "Cargo Crate" in the expedition
-- (zone 277) that have such a floor, 59 of 60. Guess: that all of them stand at once.
-- The eggs (`retail_record`): the places of zone 278's "Xenobite Egg Large" and "Xenobite
-- Egg Small", which list the same 39, that have such a floor, 35. Guess: which of the two
-- stands at which, one after the other by place.
-- The recordings (`retail_record`): the one sighting of each, "A Private Sanctum" (67967)
-- and "To-Do List" (67968). That these pages are these two creatures is read from their
-- places, one in the wing of each.
-- The panels (`client`): WorldLocation2 49354, 49355 and 49356, which objective 4635's
-- QuestDirection 2346 names. Guess: each marker lies in a wall of the client's model, so the
-- panel stands at the walked floor beside it, 0.2 to 1.0 away and 1.5 to 2.1 below.
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess)
values
  ('retail_record', 8, 67965, 3180, 4620, 9725, -765.27, -6129, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9750, -765.52, -6183, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9785, -771.18, -6141, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9791, -772.09, -6140, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9782, -770.09, -6146, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9752, -765.59, -6188, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9770, -765.96, -6222, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9826, -772.96, -6198, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9756, -765.65, -6183, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9830, -772.84, -6197, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9790, -767.46, -6242, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9828, -772.9, -6187, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9829, -772.84, -6192, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9826, -772.84, -6195, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9725, -769.21, -6084, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9824, -772.84, -6189, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9891, -782.46, -6171, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9845, -782.15, -6138, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10049, -757.68, -6011, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9845, -782.02, -6140, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10043, -772.67, -6100, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9898, -782.38, -6167, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10073, -766.42, -6127, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9891, -782.49, -6181, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10070, -766.96, -6129, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9950, -776.21, -6070, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9863, -780.56, -6031, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9945, -777.3, -6063, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9863, -780.65, -6028, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9959, -775.4, -6065, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9955, -775.4, -6073, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9988, -741.96, -6229, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9938, -769.96, -6190, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9942, -769.59, -6188, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9990, -742.34, -6253, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9982, -741.15, -6233, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9941, -769.49, -6193, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9874, -769.59, -6264, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9955, -775.71, -6068, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4619, 9855, -773.18, -5979, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10002, -761.84, -5984, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10030, -758.59, -6202, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10032, -758.59, -6198, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10052, -757.34, -6010, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4619, 9854, -773.09, -5976, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10006, -761.4, -5983, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10052, -757.15, -6007, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10031, -758.46, -6196, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4619, 9966, -760.52, -5973, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10005, -761.77, -5987, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10030, -757.96, -6192, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9982, -765.02, -6185, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9877, -770.15, -6268, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 9884, -770.09, -6264, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4619, 9906, -750.05, -5908, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4619, 9929, -749.21, -5905, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4619, 9926, -750.71, -5908, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4619, 9974, -760.46, -5963, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 8, 67965, 3180, 4620, 10002, -761.71, -5980, 0, 0, 0, 21976, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/cargo-crate-277', '20150417055610', true),
  ('retail_record', 0, 68812, 3180, 4625, 9391, -787.77, -6084, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9391, -787.8, -6073, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9397, -787.77, -6095, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9423, -787.9, -6100, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9426, -787.92, -6099, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9428, -787.93, -6100, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9438, -785.12, -6071, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9453, -788.12, -6121, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9453, -788.23, -6105, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9454, -787.9, -6151, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9458, -775.27, -6046, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9459, -787.82, -6151, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9459, -774.75, -6045, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9463, -787.85, -6152, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9466, -788.1, -6107, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9468, -788.06, -6109, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9471, -770.39, -6035, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9474, -770.29, -6034, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9476, -788.25, -6092, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9477, -772.12, -6054, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9480, -771.69, -6051, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9482, -788.32, -6084, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9499, -788.44, -6073, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9528, -788.48, -6099, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9529, -788.43, -6096, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9540, -788.82, -6095, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9543, -788.64, -6096, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9566, -783.92, -6085, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9571, -783.92, -6083, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9574, -783.92, -6082, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9575, -783.92, -6080, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9581, -783.16, -6079, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9585, -782.01, -6080, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 0, 68811, 3180, 4625, 9586, -783.16, -6097, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-small-278', '20150417062014', true),
  ('retail_record', 0, 68812, 3180, 4625, 9598, -782.01, -6079, 0, 0, 0, 37094, 0, 248, 248, 0, 0, 'http://www.jabbithole.com/npcs/xenobite-egg-large-278', '20150417060237', true),
  ('retail_record', 10, 67967, 3180, 4625, 9475, -770.46, -6036, 0, 0, 0, 26389, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/a-private-sanctum-278', '20170630022033', true),
  ('retail_record', 10, 67968, 3180, 4635, 9643, -812.08, -6549, 0, 0, 0, 26389, 0, 219, 219, 0, 0, 'http://www.jabbithole.com/npcs/to-do-list-279', '20170630074049', true),
  ('client', 10, 68856, 3180, 4628, 10246.21, -825.38, -6271.07, 0, 0, 0, 24340, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 68856, 3180, 4627, 10270.21, -815.02, -6193.07, 0, 0, 0, 24340, 0, 219, 219, 0, 0, null, null, false),
  ('client', 10, 68856, 3180, 4629, 10436.21, -844.6, -6223.07, 0, 0, 0, 24340, 0, 219, 219, 0, 0, null, null, false);
