-- Twenty-nine more rows of `arrival_objective` (0038, 0043): visible, required scripted
-- objectives with a marker whose text asks to be at a place, or to use or watch something
-- there, each done when the player stands at one of its markers (genesis_prime/game/objective,
-- `script_of`) instead of when the quest is accepted. No creature of the objective's reward
-- pane is one the client offers a click on, so the position is the one thing the server can
-- see of the step. The reach of each marker is the client's own (WorldLocation2 radius, as
-- `IsPlayerAtWorldLocation` tests it). No earlier objective of the quest and no spawn of the
-- giver of the quest holds the marker, so the objective does not complete the moment it opens.
-- The giver creature of each row's quest is spawned, so a player can take the quest.
-- The table keeps no reason column (0053), so the text each row was chosen from stands in the
-- comment above it.

insert into arrival_objective (objective_id, source) values
  -- Quest2 4508 "Taken Away", objective text "Check on $(creature=16604) in the XAS Forward Camp" (marker radius 1 m)
  (6159, 'server_choice'),
  -- Quest2 4907 "Power of Air", objective text "Wait for $(creature=18489) to activate the Control Panel on Skywind Beach" (marker radius 1 m)
  (7089, 'server_choice'),
  -- Quest2 4762 "This Little Land of Mines", objective text "Wait for a $(creature=19387) to detonate antitank mines near the Overrun Outpost" (marker radius 1 m)
  (7116, 'server_choice'),
  -- Quest2 5108 "High Level Infiltration", objective text "Board the infiltration chopper at the Thermock Hold Landing Pad" (marker radius 1.4 m)
  (7319, 'server_choice'),
  -- Quest2 5108 "High Level Infiltration", objective text "Base jump from the infiltration chopper into Junction Snowshadow" (marker radius 25.1 m)
  (7320, 'server_choice'),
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
  -- Quest2 8076 "Side Effects", objective text "Subdue $(creature=58789) in Twilight Grove" (marker radius 8.6 m)
  (15927, 'server_choice'),
  -- Quest2 7752 "Side Effects", objective text "Subdue $(creature=58789) in Twilight Grove" (marker radius 8.6 m)
  (15931, 'server_choice'),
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
  -- Quest2 7913 "Sample the Brew", objective text "Wait for $creature=37927 to receive the shipment of Soulrot Canisters" (2 markers of radius 25 m)
  (18026, 'server_choice'),
  -- Quest2 9875 "Bloodfire Village Amenities", objective text "Select the Bloodfire Village Mailbox" (marker radius 5 m)
  (18908, 'server_choice'),
  -- Quest2 9875 "Bloodfire Village Amenities", objective text "Select the Bloodfire Village $(creature=10817)" (marker radius 5 m)
  (18910, 'server_choice'),
  -- Quest2 9875 "Bloodfire Village Amenities", objective text "Select the Bloodfire Village Taxi Kiosk" (marker radius 1 m)
  (18911, 'server_choice');
