-- Twenty-two more rows of `arrival_objective` (0038, 0043): visible, required scripted
-- objectives with a marker whose text asks to be at a place, or to use or watch something
-- there, each done when the player stands at one of its markers (genesis_prime/game/objective,
-- `script_of`) instead of when the quest is accepted. The reach of each marker is the client's
-- own (WorldLocation2 radius, as `IsPlayerAtWorldLocation` tests it).
-- Left out on purpose: the steps whose text asks to wait for something (the player waits at
-- the marker for nothing), the steps that ask for a fight or a base jump, and the steps whose
-- chopper or transport the server does not build.
-- Two rows, 15723 and 15737, name a transport officer the client offers a click on; the server
-- builds no activate spell for that click, so the click table takes neither, and standing at
-- the officer completes the step without the trip. Every other row has no reward pane or a pane
-- with no creature the client offers a click on.
-- Eight rows share their marker with an earlier objective of the quest (7551, 7915, 8328, 8968,
-- 9998, 10314, 11553, 16568): the client's flag 2 keeps such a row closed behind the earlier
-- objective, and it completes once that one is done if the player still stands at the marker.
-- No spawn of the giver of a row's quest holds the marker, so no row completes the moment it
-- opens, and each giver is spawned, so a player can take the quest (both are checked by
-- `no_arrival_row_marker_holds_a_spawn_of_its_quests_giver_test`).
-- The table keeps no reason column (0053), so the text each row was chosen from stands in the
-- comment above it.

insert into arrival_objective (objective_id, source) values
  -- Quest2 4508 "Taken Away", objective text "Check on $(creature=16604) in the XAS Forward Camp" (marker radius 1 m)
  (6159, 'server_choice'),
  -- Quest2 4766 "Show and Tell", objective text "Listen to $(creature=22274)" (marker radius 1 m)
  (7551, 'server_choice'),
  -- Quest2 5372 "Every Contingency", objective text "Listen to the Tracking Device's recording in Murmurwood Forest" (marker radius 1 m)
  (7915, 'server_choice'),
  -- Quest2 5547 "A Shiny Wedding at Last", objective text "Observe $(creature=24118) and $(creature=24142) exchange vows in Wigwalli Village" (marker radius 1 m)
  (8328, 'server_choice'),
  -- Quest2 5662 "Person of Interest", objective text "Listen to $p(creature=33929)s intercepted comm call in Hycrest" (marker radius 16 m)
  (8419, 'server_choice'),
  -- Quest2 5914 "Delivering the Bad News", objective text "Eavesdrop on $p(creature=26119)s conversation with his superior, $(creature=26743) in Owanee Research Station" (marker radius 7.3 m)
  (8968, 'server_choice'),
  -- Quest2 5841 "Hostile Takeover", objective text "Learn the fate of the $(creature=26027) in Prosperity Junction" (marker radius 1 m)
  (9209, 'server_choice'),
  -- Quest2 6269 "Cracking the Code", objective text "Listen to the Exile communique" (marker radius 1 m)
  (9998, 'server_choice'),
  -- Quest2 6605 "Against All Odds", objective text "Confront $(creature=30238) about his reasons for being in the Larallen Highlands" (marker radius 1 m)
  (10314, 'server_choice'),
  -- Quest2 6604 "Vigilance", objective text "Break up the fighting at the The Emperor's Blessing" (marker radius 16 m)
  (11553, 'server_choice'),
  -- Quest2 8768 "Return to Illium", objective text "Speak to the $(creature=45780) at the Transport Terminal in Whitevale" (marker radius 1 m)
  (15723, 'server_choice'),
  -- Quest2 8767 "Back to Thayd", objective text "Speak to the $(creature=45780) at the Transport Terminal in Whitevale" (marker radius 1 m)
  (15737, 'server_choice'),
  -- Quest2 9087 "Touring Woodhaven", objective text "Open the Woodhaven Mailbox" (marker radius 1 m)
  (16430, 'server_choice'),
  -- Quest2 9087 "Touring Woodhaven", objective text "Use the Woodhaven Taxi Stand" (marker radius 1 m)
  (16434, 'server_choice'),
  -- Quest2 9087 "Touring Woodhaven", objective text "Select the Woodhaven Transmat Terminal" (marker radius 1.5 m)
  (16461, 'server_choice'),
  -- Quest2 9006 "Viral Antibodies", objective text "Check on $(creature=52071) in Exo-Lab Y23's Recontamination Room" (marker radius 1 m)
  (16568, 'server_choice'),
  -- Quest2 9164 "Touring Tremor Ridge", objective text "Open the $(creature=54655) in Tremor Ridge" (marker radius 3 m)
  (16582, 'server_choice'),
  -- Quest2 9164 "Touring Tremor Ridge", objective text "Use the $(creature=34460) in Tremor Ridge" (marker radius 3 m)
  (16583, 'server_choice'),
  -- Quest2 9164 "Touring Tremor Ridge", objective text "Select the $(creature=13559) in Tremor Ridge" (marker radius 3 m)
  (16584, 'server_choice'),
  -- Quest2 9875 "Bloodfire Village Amenities", objective text "Select the Bloodfire Village Mailbox" (marker radius 5 m)
  (18908, 'server_choice'),
  -- Quest2 9875 "Bloodfire Village Amenities", objective text "Select the Bloodfire Village $(creature=10817)" (marker radius 5 m)
  (18910, 'server_choice'),
  -- Quest2 9875 "Bloodfire Village Amenities", objective text "Select the Bloodfire Village Taxi Kiosk" (marker radius 1 m)
  (18911, 'server_choice');
