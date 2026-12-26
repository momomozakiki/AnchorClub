-- Singapore move, step 8: run on the NEW project (anchorclub-sg) after the last copy. Removes the copy tools, the
-- one-time key and the two extensions that only the move needed.
drop schema if exists singapore_move cascade;
drop extension if exists http;
drop extension if exists dblink;
select to_regnamespace('singapore_move') is null as tidy;
