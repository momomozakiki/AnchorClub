"""Ten ways people send pictures and documents. Counts for one receiving phone (Ali) and for data moved."""
def run(name,sends,note=''):
    # sends: list of (fingerprint, MB, ali_receives, sender_has_it_in_folder)
    folder=set(); every=one=dn_every=dn_one=0; c_every=0
    for f,mb,ali in sends:
        if ali: every+=mb; c_every+=1; dn_every+=mb
        if ali and f not in folder: folder.add(f); one+=mb; dn_one+=mb
    print(f'{name} | {c_every} | {len(folder)} | {every:.1f} | {one:.1f} | {100-100*one/every if every else 0:.0f}% {note}')
print('way | copies if copied each time | copies in the folder | MB each time | MB in the folder | saved')
run('Club poster sent to 6 groups Ali is in',[('poster',.25,1)]*6)
run('20 different holiday photos in one group',[(f'p{i}',.25,1) for i in range(20)])
run('A photo Ali got is sent on by others, 5 times',[('x',.25,1)]*6)
run('Ali sends a received PDF on to 4 chats',[('pdf',2,1)]+[('pdf',2,1)]*4)
run('Two people who do not know each other send the same PDF',[('law.pdf',2,1),('law.pdf',2,1)])
run('Price list edited 3 times, same name',[('v1',1,1),('v2',1,1),('v3',1,1)])
run('Same gallery photo picked again, app remembers it',[('g',.25,1)]*3)
run('Same gallery photo sent from two phones, each shrinks it',[('g-phone1',.25,1),('g-phone2',.25,1)])
run('Saved picture sent back unchanged',[('s',.25,1),('s',.25,1)])
run('Screenshot of a picture Ali already has',[('pic',.25,1),('shot',.4,1)])
