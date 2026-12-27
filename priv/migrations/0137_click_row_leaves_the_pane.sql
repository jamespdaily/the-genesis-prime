-- Objective 9002 (quest 5918, index 1) leaves `click_objective` (0047). Its pane creature
-- 26436 links the quest's objective 0 in its own row, and the client offers a closed link no
-- use (0x140479560): once objective 0 is done there is nothing left to click. With no row the
-- objective is a stand-in done on accept, a temporary guess and not the client's rule; its
-- flags 3 (earlier objectives first) keep it closed until objective 0 is done.

delete from click_objective where objective_id = 9002;
