-- Singapore move, step 5: run ONE of these on the NEW project (anchorclub-sg). Each says how many were copied.

-- Way A, within an hour of step 4:
select singapore_move.copy_with_key();

-- Way B, only the owner, without steps 4 and 7. Never save this query, and never send it to anyone:
-- select singapore_move.copy_with_password('the old project''s session pooler address, with its password in it');
