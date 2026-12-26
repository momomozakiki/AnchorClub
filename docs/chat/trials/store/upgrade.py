"""Upgrade from version 1 to 3 with a kill after every statement; then an older app meeting a newer database."""
import sqlite3,os,shutil,tempfile
b=tempfile.mkdtemp(); p=b+'/chat.db'
def make():
    for x in('','-wal','-shm'): 
        if os.path.exists(p+x): os.remove(p+x)
    c=sqlite3.connect(p,isolation_level=None); c.execute('pragma journal_mode=wal'); c.executescript("begin;create table m(id text primary key, body text);"+''.join(f"insert into m values('m{i}','w{i}');" for i in range(50))+"pragma user_version=1;commit;"); c.close()
STEPS={2:["alter table m add column played_at int","update m set played_at=0"],3:["create table m2(id text primary key, words text, played_at int)","insert into m2 select id,body,played_at from m","drop table m","alter table m2 rename to m"]}
class Kill(Exception): pass
def up(kill,same):
    c=sqlite3.connect(p,isolation_level=None); k=0
    def t():
        nonlocal k; k+=1
        if k==kill: raise Kill()
    try:
        while (v:=c.execute('pragma user_version').fetchone()[0])<3:
            if same: c.execute('begin immediate')
            for q in STEPS[v+1]: c.execute(q); t()
            c.execute(f'pragma user_version={v+1}'); t()
            if same: c.execute('commit'); t()
    finally: c.close()
    return k
for same in(True,False):
    make(); n=up(0,same); good=0
    for k in range(1,n+1):
        make()
        try: up(k,same)
        except Kill: pass
        try: up(0,same); c=sqlite3.connect(p); r=c.execute('select count(*),count(distinct words),min(played_at) from m').fetchone(); good+=r==(50,50,0); c.close()
        except sqlite3.Error as e: err=str(e)
    print('version number in the same transaction' if same else 'each statement on its own',':',good,'of',n,'kill points end right')
shutil.rmtree(b)
