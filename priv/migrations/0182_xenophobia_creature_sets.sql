-- QuestObjectives 14171 (quest 7896 Xenophobia) and 14538 (quest 8040 Xenophobia), type 32:
-- the reward pane of both is TargetGroup 7090, type 9 with the words 50243, 50302, 50303,
-- 50304 and 50305. Jabbithole's pages of these five creatures name "Xenophobia" among their
-- quests (zone Grimvault, captured 2017-09): Ridgepaw Sniffer 56489, Ridgepaw Hunter 56490,
-- Spineridge Agent 38079, Spineridge Watcher 38082 and Spineridge Operative 38083. The set
-- is the group's first word, the server's pick: no client table and no record says which
-- creature has which value.
insert into content.creature_set (creature_id, set_id, source) values
  (56489, 50243, 'retail_record'),
  (56490, 50243, 'retail_record'),
  (38079, 50243, 'retail_record'),
  (38082, 50243, 'retail_record'),
  (38083, 50243, 'retail_record');
