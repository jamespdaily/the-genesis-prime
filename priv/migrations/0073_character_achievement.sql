-- The achievements a character holds, one row for each entry the client's list keeps. A
-- character with no row for an achievement has the empty entry the client seeds itself.
--
-- An entry is what the client's 0xAE list carries for it: two 32-bit words, whose meaning is
-- the achievement's (a progress counter, a bit mask of a checklist's parts), and the completion
-- time as a Windows FILETIME, 0 while the achievement is not complete. The checks name the
-- limits of those values: an achievement id is above 0, each word is one 32-bit word, and a
-- completion time is not negative. Whether an achievement exists is not decided here: the list
-- sent to the client leaves out an id its Achievement table lacks.
create table character_achievement (
  character_id bigint not null,
  achievement_id integer not null,
  word_a bigint not null,
  word_b bigint not null,
  completed_filetime bigint not null,
  constraint character_achievement_pkey primary key (character_id, achievement_id),
  constraint character_achievement_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint character_achievement_id_is_positive
    check (achievement_id > 0),
  constraint character_achievement_word_a_in_range
    check (word_a between 0 and 4294967295),
  constraint character_achievement_word_b_in_range
    check (word_b between 0 and 4294967295),
  constraint character_achievement_completed_filetime_is_not_negative
    check (completed_filetime >= 0)
);
comment on table character_achievement is 'The achievement entries of a character, one row for each; the list the client is sent at world entry is these rows, in achievement id order.';
comment on column character_achievement.achievement_id is 'The Achievement row, as the client''s table numbers it; whether it exists is not decided here.';
comment on column character_achievement.word_a is 'The entry''s first 32-bit word as the client''s 0xAE reader takes it; the achievement''s kind gives its meaning.';
comment on column character_achievement.word_b is 'The entry''s second 32-bit word as the client''s 0xAE reader takes it; the achievement''s kind gives its meaning.';
comment on column character_achievement.completed_filetime is 'The completion time as a Windows FILETIME (100 ns ticks since 1601), 0 while the achievement is not complete.';
