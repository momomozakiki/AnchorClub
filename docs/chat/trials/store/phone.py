"""The phone's store from docs/chat.md, sections 5 and 8, as a trial: a REAL SQLite file and REAL files. Not app code, and
the tables are shorter than the plan's. The app can die at every step(...) call. R holds the rules that are on. Which rule is which:
  P1 file_first, journal, redo   P2 one_transaction, draft_with_send   P3 ack_after_commit, ack_all_pointers, say_not_needed
  P4 no_erase_while_sending      P5 erase_marks                        P6 removal_once, strip_waiting (server, R5)
  P8 acts_in_journal             check at start startup_check          section 8 frames, copy_not_move, one_id, draft_row_first"""
import sqlite3, os, hashlib, json, shutil
class Crash(Exception): pass
class Full(Exception): pass
RULES={'ack_after_commit', 'ack_all_pointers', 'acts_in_journal', 'check_print', 'copy_not_move', 'draft_row_first', 'draft_with_send', 'erase_marks', 'file_first', 'frames', 'journal', 'known_draft', 'no_erase_while_sending', 'one_id', 'one_transaction', 'redo', 'removal_once', 'say_not_needed', 'startup_check', 'strip_waiting', 'text_reserve'}
V1="""
create table meta(k text primary key, v int) without rowid; insert into meta values('removed_after',0);
create table chats(id text primary key, name text, stay int not null default 0, after_no int not null default 0, gone_after int not null default 0, read_no int not null default 0, state text not null default 'in');
create table messages(id text primary key, chat_id text not null, no int, sender text, body text, reply_to text, at real, state text not null, gone int not null default 0, file_gone int not null default 0, unique(chat_id,no)) without rowid;
create table files(print text primary key, size int not null, type text, state text not null check(state in('here','waiting','missing','erasing','removing','removed')), never int not null default 0) without rowid;
create table file_links(message_id text primary key references messages(id) on delete cascade, print text not null references files(print), name text) without rowid;
create index file_links_print on file_links(print);
create table outbox(id text primary key, body text not null, created real, tries int not null default 0) without rowid;
create table drafts(id text primary key, chat_id text not null, state text not null) without rowid;
create table to_ack(chat_id text, no int, kind text, primary key(chat_id,no,kind)) without rowid;
create table source_prints(source text primary key, print text not null) without rowid;
"""
def pr(b): return hashlib.sha256(b).hexdigest()
class Phone:
    def __init__(s,dir,R,fault,person):
        s.d=dir; s.R=R; s.f=fault; s.person=person; s.free=10**9; s.events=[]
        os.makedirs(dir+'/files',exist_ok=True); os.makedirs(dir+'/tmp',exist_ok=True); os.makedirs(dir+'/voice',exist_ok=True); s.db=None; s.rebuilt=0
    def step(s,name): s.f(s,name)
    # ---------- opening
    def open(s):
        p=s.d+'/chat.db'
        try: s._open(p)
        except sqlite3.DatabaseError as e:
            if 'full' in str(e): raise
            s.rebuild()
        if 'redo' in s.R:
            f=s.f; s.f=lambda *a:None; s.redo(); s.f=f
        if 'startup_check' in s.R: s.startup_check()
        return s
    def _open(s,p):
        s.db=sqlite3.connect(p,isolation_level=None); c=s.db
        c.execute('pragma journal_mode=wal'); c.execute('pragma synchronous=full'); c.execute('pragma foreign_keys=on')
        if c.execute('pragma quick_check').fetchone()[0]!='ok': raise sqlite3.DatabaseError('damaged')
        if c.execute('pragma user_version').fetchone()[0]==0:
            c.executescript('begin;'+V1+'pragma user_version=1;commit;')
    def close(s):
        if s.db: s.db.close(); s.db=None
    def die(s):                                            # the app is killed: an open transaction is simply gone
        if s.db:
            try: s.db.execute('rollback')
            except Exception: pass
            s.db.close(); s.db=None
    def tx(s):
        class T:
            def __enter__(t): s.db.execute('begin immediate') if 'one_transaction' in s.R else None
            def __exit__(t,e,v,b):
                if 'one_transaction' in s.R: s.db.execute('commit' if e is None else 'rollback')
        return T()
    def q(s,sql,*a): return s.db.execute(sql,a).fetchall()
    def path(s,p): return f'{s.d}/files/{p}'
    # ---------- files
    def put_file(s,data,p):                                # temp name, then rename: the folder never holds half a file
        if s.free-len(data)<(RESERVE if 'text_reserve' in s.R else 0): raise Full()
        t=f'{s.d}/tmp/{p[:12]}'
        with open(t,'wb') as h: h.write(data); s.step('half file'); h.flush(); os.fsync(h.fileno())
        s.step('temp written'); os.replace(t,s.path(p)); s.free-=len(data); s.step('file saved, no record')
    def startup_check(s):
        for t in os.listdir(s.d+'/tmp'): os.remove(f'{s.d}/tmp/{t}')
        rows=dict(s.q('select print,state from files')); disk=set(os.listdir(s.d+'/files')); size=dict(s.q('select print,size from files'))
        for p,st in rows.items():
            if st in('erasing','removing'):
                if p in disk: os.remove(s.path(p)); disk.discard(p)
                s.db.execute('update files set state=? where print=?',('missing' if st=='erasing' else 'removed',p))
            elif st=='here' and (p not in disk or os.path.getsize(s.path(p))!=size[p]):
                if p in disk: os.remove(s.path(p)); disk.discard(p)
                s.db.execute("update files set state='missing' where print=?",(p,))
            elif st in('waiting','missing') and p in disk: s.adopt(p)
            elif st=='removed' and p in disk: os.remove(s.path(p)); disk.discard(p)
        for p in disk-set(rows): s.adopt(p)
        s.voice_check()
    def adopt(s,p):                                        # a whole file with no record: check it, then give it one
        b=open(s.path(p),'rb').read()
        if pr(b)!=p: os.remove(s.path(p)); return
        with s.tx():
            s.db.execute("insert into files values(?,?,?,'here',0) on conflict(print) do update set state='here',size=excluded.size",(p,len(b),None))
            s.db.execute("insert or ignore into to_ack select m.chat_id,m.no,'file' from file_links l join messages m on m.id=l.message_id where l.print=? and m.no is not null",(p,))
    # ---------- sending
    def compose(s,chat,mid,body,data=None,name=None,at=0,source=None,draft=None):
        p=None
        if data is not None:
            known=s.q('select print from source_prints where source=?',source) if source else []
            p=known[0][0] if known else pr(data)
            st=s.q('select state from files where print=?',p)
            if s.q('select 1 from files where print=? and never=1',p): return None
            if not (st and st[0][0]=='here'):
                if 'file_first' in s.R: s.put_file(data,p)
        s.jot('own',dict(id=mid,chat=chat,body=body,print=p,name=name,at=at))
        s.step('own journal written')
        with s.tx():
            s.step('in send transaction')
            if p:
                s.db.execute("insert into files values(?,?,'x','here',0) on conflict(print) do update set state='here',size=excluded.size",(p,len(data))); s.step('file record')
                if 'ack_all_pointers' in s.R: s.ack_links(p)
                if source: s.db.execute('insert or ignore into source_prints values(?,?)',(source,p))
            s.db.execute('insert into messages(id,chat_id,no,sender,body,at,state) values(?,?,null,?,?,?,?)',(mid,chat,s.person,body,at,'waiting')); s.step('message record')
            if p: s.db.execute('insert into file_links values(?,?,?)',(mid,p,name))
            s.db.execute('insert into outbox values(?,?,?,0)',(mid,json.dumps(dict(chat=chat,body=body,print=p,size=len(data) if p else None,name=name)),at)); s.step('end of send transaction')
            if draft and 'draft_with_send' in s.R: s.db.execute('delete from drafts where id=?',(draft,))
        if p and 'file_first' not in s.R and not os.path.exists(s.path(p)): s.put_file(data,p)
        return p
    # ---------- voice: the recording is its own file until it is sent
    def vp(s,d): return f'{s.d}/voice/{d}'
    def record(s,d,chat,frames,call_at=None):
        if 'draft_row_first' in s.R: s.db.execute("insert into drafts values(?,?,'recording')",(d,chat)); s.step('draft noted')
        with open(s.vp(d),'wb') as h:
            for i in range(min(frames,LIMIT)):
                if call_at==i: break                                  # a call: stop and keep, never go on
                if s.free<20: break
                f=bytes([255,241,i])+d.encode().ljust(6,b' ')+bytes([len(d)])
                h.write(f[:5]); h.flush(); s.step('half a sound frame'); h.write(f[5:]); h.flush(); s.free-=10
        s.step('recording stopped')
        if 'draft_row_first' not in s.R: s.db.execute("insert into drafts values(?,?,'recording')",(d,chat))
        s.db.execute("update drafts set state='ready' where id=?",(d,))
    def voice_send(s,d,mid,at):
        c=s.q("select chat_id from drafts where id=? and state='ready'",d)
        if not c or s.q('select 1 from messages where id=?',mid): return
        b=open(s.vp(d),'rb').read() if os.path.exists(s.vp(d)) else b''
        if 'frames' in s.R: b=b[:len(b)//10*10]
        if not b: s.voice_cancel(d); return
        if 'copy_not_move' not in s.R: b0=b; os.replace(s.vp(d),s.path(pr(b))); s.step('recording moved')
        p=s.compose(c[0][0],mid,'voice '+d if 'known_draft' in s.R else f'voice {d} {mid}',b,'voice',at=at,draft=d); s.step('voice sent, recording file left')
        if p is None: return
        if 'draft_with_send' not in s.R: s.db.execute('delete from drafts where id=?',(d,))
        if os.path.exists(s.vp(d)): os.remove(s.vp(d))
        return p
    def voice_cancel(s,d):
        s.db.execute("update drafts set state='cancelled' where id=?",(d,)); s.step('cancel marked')
        if os.path.exists(s.vp(d)): os.remove(s.vp(d))
        s.step('recording file gone, row left'); s.db.execute('delete from drafts where id=?',(d,))
    def voice_check(s):
        rows=dict(s.q('select id,state from drafts')); disk=set(os.listdir(s.d+'/voice'))
        for d,st in rows.items():
            n=os.path.getsize(s.vp(d))//10 if d in disk else 0
            if st=='cancelled' or n==0:
                if d in disk: os.remove(s.vp(d)); disk.discard(d)
                s.db.execute('delete from drafts where id=?',(d,))
            elif st=='recording':
                b=open(s.vp(d),'rb').read()[:n*10] if 'frames' in s.R else open(s.vp(d),'rb').read()
                open(s.vp(d),'wb').write(b); s.db.execute("update drafts set state='ready' where id=?",(d,))
        for d in disk-set(rows):                                      # no row: already sent, or the database was rebuilt
            b=open(s.vp(d),'rb').read(); b=b[:len(b)//10*10]
            if not b or (s.q('select 1 from messages where id=?',d) if 'one_id' in s.R else s.q('select 1 from files where print=?',pr(b))): os.remove(s.vp(d))
            else: s.db.execute("insert into drafts values(?,'c1','ready')",(d,))
    def sent(s,mid,no):
        with s.tx():
            s.db.execute("update messages set no=?,state='sent' where id=? and no is null",(no,mid)); s.step('marking sent'); s.db.execute('delete from outbox where id=?',(mid,))
    # ---------- receiving
    def jot(s,kind,o):
        if 'journal' in s.R:
            with open(s.d+'/journal','a') as h: h.write(json.dumps([kind,o])+'\n'); h.flush(); os.fsync(h.fileno())
    def apply(s,chat,r):
        """one page of events and delete marks, and how far we are, all in one transaction"""
        have=s.q('select after_no,gone_after,stay from chats where id=?',chat)
        if 'ack_after_commit' not in s.R: s.server_ack(chat,r['upto'])
        s.jot('page',dict(chat=chat,r=r)); s.step('journal written')
        with s.tx():
            s._apply(chat,r); s.step('end of receive transaction')
    def _apply(s,chat,r):
        done=s.q("select v from meta where k='removed_after'")[0][0]
        for (rn,p,never) in r['removed']:                    # removals first, each one once, by its own number
            if rn<=done and 'removal_once' in s.R: continue
            s.db.execute("update messages set file_gone=1 where id in(select message_id from file_links where print=?)",(p,)); s.db.execute('delete from file_links where print=?',(p,))
            s.db.execute("insert into files values(?,0,null,'removing',?) on conflict(print) do update set state='removing',never=max(never,excluded.never)",(p,never))
            s.db.execute("update meta set v=max(v,?) where k='removed_after'",(rn,))
        for e in r['items']:
            if e['kind']=='msg':
                s.db.execute("insert into messages(id,chat_id,no,sender,body,at,state) values(?,?,?,?,?,?,'got') on conflict(id) do update set no=excluded.no,state=case when messages.state='waiting' then 'sent' else messages.state end",(e['id'],chat,e['no'],e['by'],e['body'],e['at'])); s.step('one message saved')
                s.db.execute('delete from outbox where id=?',(e['id'],))
                if e.get('print') and e['body'] is not None and not s.q('select 1 from messages where id=? and gone>0',e['id']):
                    s.db.execute("insert into files values(?,?,'x','waiting',0) on conflict(print) do nothing",(e['print'],e['size']))
                    s.db.execute("update files set state='waiting' where print=? and state in('missing','removing','removed','erasing')",(e['print'],))
                    s.db.execute('insert or ignore into file_links values(?,?,?)',(e['id'],e['print'],e['name']))
                    if s.q("select 1 from files where print=? and state='here'",e['print']): s.db.execute("insert or ignore into to_ack values(?,?,'file')",(chat,e['no']))
                if e.get('print') and 'say_not_needed' in s.R and s.q('select 1 from messages where id=? and gone>0',e['id']): s.db.execute("insert or ignore into to_ack values(?,?,'file')",(chat,e['no']))
                if e['body'] is None: s._gone(e['id'])
        for t in r['gone']: s._gone(t)
        s.db.execute('insert into chats(id,after_no,gone_after) values(?,?,?) on conflict(id) do update set after_no=max(after_no,excluded.after_no),gone_after=max(gone_after,excluded.gone_after)',(chat,r['upto'],r['gone_upto']))
    def _gone(s,mid):
        s.db.execute('update messages set body=null,gone=max(gone,1) where id=?',(mid,)); s.db.execute('delete from file_links where message_id=?',(mid,))
    def hide(s,mid):                                       # "Delete for me"
        if 'acts_in_journal' in s.R: s.jot('hide',mid); s.step('hide in the journal')
        with s.tx(): s.db.execute('delete from outbox where id=?',(mid,)); s.db.execute('update messages set gone=2,body=null where id=?',(mid,)); 'say_not_needed' in s.R and s.db.execute("insert or ignore into to_ack select m.chat_id,m.no,'file' from messages m join file_links l on l.message_id=m.id where m.id=? and m.no is not null",(mid,)); s.db.execute('delete from file_links where message_id=?',(mid,))
    def finish_removals(s):
        for (p,st) in s.q("select print,state from files where state in('erasing','removing')"):
            s.step('before deleting a file')
            if os.path.exists(s.path(p)): s.free+=os.path.getsize(s.path(p)); os.remove(s.path(p))
            s.step('file deleted, record not yet')
            s.db.execute('update files set state=? where print=?',('missing' if st=='erasing' else 'removed',p))
    def erase(s,p):                                        # "Erase from this phone"
        if 'no_erase_while_sending' in s.R and s.q('select 1 from outbox where body like ?',f'%{p}%'): return
        if 'erase_marks' in s.R: s.db.execute("update files set state='erasing' where print=? and state='here'",(p,)); s.step('marked erasing'); s.finish_removals()
        else:
            s.db.execute("update files set state='missing' where print=? and state='here'",(p,)); s.step('marked erasing')
            if os.path.exists(s.path(p)): os.remove(s.path(p))
    def fetch(s,download):
        for (p,) in s.q("select print from files where state='waiting'"):
            got=None
            for chat,no in s.q("select m.chat_id,m.no from file_links l join messages m on m.id=l.message_id where l.print=? and m.no is not null order by m.no desc",p):
                b=download(s,chat,no)
                if b is None: continue
                if 'check_print' in s.R and pr(b)!=p: s.db.execute("insert or ignore into to_ack values(?,?,'file')",(chat,no)); continue
                got=b; break
            if got is None: s.db.execute("update files set state='missing' where print=? and state='waiting'",(p,)); continue
            if 'file_first' in s.R: s.put_file(got,p); s._here(p)
            else: s._here(p); s.step('record saved, no file'); s.put_file(got,p)
    def ack_links(s,p): s.db.execute("insert or ignore into to_ack select m.chat_id,m.no,'file' from file_links l join messages m on m.id=l.message_id where l.print=? and m.no is not null",(p,))
    def _here(s,p):
        with s.tx():
            s.db.execute("update files set state='here',size=? where print=? and state in('waiting','missing')",(os.path.getsize(s.path(p)) if os.path.exists(s.path(p)) else 0,p)); s.step('marking here')
            s.db.execute("insert or ignore into to_ack select m.chat_id,m.no,'file' from file_links l join messages m on m.id=l.message_id where l.print=? and m.no is not null",(p,))
    # ---------- safety copy and rebuild
    def nightly(s):
        t=s.d+'/copy.tmp'
        if os.path.exists(t): os.remove(t)
        s.db.execute('vacuum into ?',(t,)); s.step('copy made'); os.replace(t,s.d+'/copy.db'); s.step('copy in place')
        if 'journal' in s.R: open(s.d+'/journal','w').close()        # the journal only covers what is newer than the copy
    def replay_own(s,k,o):
        if k=='hide':
            R=s.R; s.R=R-{'acts_in_journal'}; s.hide(o); s.R=R
        elif k=='own' and not s.q('select 1 from messages where id=?',o['id']):
            with s.tx():
                s.db.execute("insert into messages(id,chat_id,no,sender,body,at,state) values(?,?,null,?,?,?,'waiting')",(o['id'],o['chat'],s.person,o['body'],o['at']))
                if o['print']: s.db.execute("insert into files values(?,0,'x','missing',0) on conflict(print) do update set state='missing' where files.state<>'here' and files.never=0",(o['print'],)); s.db.execute('insert into file_links values(?,?,?)',(o['id'],o['print'],o['name']))
                s.db.execute('insert into outbox values(?,?,?,0)',(o['id'],json.dumps(dict(chat=o['chat'],body=o['body'],print=o['print'],size=None,name=o['name'])),o['at'])); s.db.execute('delete from drafts where id=?',(o['id'],))
    def redo(s):                                           # Send or Delete was pressed, then the app died before the database had it
        if not os.path.exists(s.d+'/journal'): return
        for l in open(s.d+'/journal'):
            try: k,o=json.loads(l)
            except ValueError: continue
            if k!='page': s.replay_own(k,o)
    def rebuild(s):
        s.rebuilt+=1; s.close()
        for x in('chat.db','chat.db-wal','chat.db-shm'):
            if os.path.exists(f'{s.d}/{x}'): os.remove(f'{s.d}/{x}')
        if os.path.exists(s.d+'/copy.db'): shutil.copy(s.d+'/copy.db',s.d+'/chat.db')
        s._open(s.d+'/chat.db')
        if 'journal' in s.R and os.path.exists(s.d+'/journal'):
            for l in open(s.d+'/journal'):
                try: k,o=json.loads(l)
                except ValueError: continue                              # the last line may be cut short
                f=s.f; s.f=lambda *a:None
                if k=='page':
                    with s.tx(): s._apply(o['chat'],o['r'])
                else: s.replay_own(k,o)
                s.f=f
RESERVE=50
LIMIT=12
