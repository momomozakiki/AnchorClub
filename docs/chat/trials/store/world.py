"""Random days on three phones with the plan's rules, a REAL SQLite file and REAL files. Not app code.
  python world.py               200 stories of each kind: calm, crashes, full phone, damaged database
  python world.py 1000 rules    each rule switched off, one at a time, to see what it protects
  python world.py 500 voice+crash one_id      your own mix of features, and rules to switch off
Features: hide (delete for me), voice, crash (killed at a marked step), full (phone or database), damage (bad bytes in chat.db).
Sizes are tiny on purpose: one sound frame is 10 bytes, 2 minutes is 12 frames, a photo 5 to 30 bytes."""
import os, sys
if os.environ.get('PYTHONHASHSEED') != '0':                       # same stories on every run and every computer
    import subprocess; sys.exit(subprocess.call([sys.executable, *sys.argv], env={**os.environ, 'PYTHONHASHSEED': '0'}))
import random, shutil, collections, sqlite3, tempfile, phone as M
from phone import Phone, Crash, Full, RULES, pr
class Server:
    def __init__(s,R): s.R=R; s.no=collections.Counter(); s.ev=collections.defaultdict(dict); s.ids={}; s.fact={}; s.got={}; s.phones=[]; s.wait={}; s.gone=collections.defaultdict(dict); s.removed=[]; s.blocked=set(); s.sent={}
    def push(s,who,o,mid,data,at):
        c=o['chat']
        if mid in s.ids: return s.ids[mid]
        if o['print'] and o['print'] in s.blocked: return -1
        if o['print'] and data is None: return None                       # the file has to come with it
        s.no[c]+=1; n=s.no[c]; s.ids[mid]=n; s.fact[mid]=(c,n,who); s.sent[mid]=(c,o['body'],o['print'])
        s.ev[c][n]=dict(kind='msg',id=mid,no=n,by=who,body=o['body'],print=o['print'],size=len(data) if data else None,name=o['name'],at=at)
        if o['print']: s.wait[(c,n)]=dict(data=data,need={p.d for p in s.phones})
        return n
    def delete(s,who,mid):
        c,n,by=s.fact[mid]
        if by!=who or n in s.gone[c].values() and mid in s.gone[c]: return
        s.no[c]+=1; s.gone[c][mid]=s.no[c]; s.ev[c][s.no[c]]=dict(kind='del',id='d'+mid,no=s.no[c],by=who,body=None,at=0); s.wait.pop((c,n),None)
        if n in s.ev[c]: s.ev[c][n]['body']=None
    def club_remove(s,p,never):
        s.removed.append((len(s.removed)+1,p,int(never)))
        if never: s.blocked.add(p)
        for k in [k for k,w in s.wait.items() if pr(w['data'])==p]: s.wait.pop(k)
        if 'strip_waiting' in s.R:
          for c in s.ev:
            for e in s.ev[c].values():
                if e.get('print')==p: e['print']=None
    def pull(s,c,after,gone_after):
        it=[dict(e) for n,e in sorted(s.ev[c].items()) if n>after][:4]; floor=min(s.ev[c],default=s.no[c]+1)
        return dict(items=it,upto=it[-1]['no'] if it else max(after,s.no[c]),gone=[t for t,n in s.gone[c].items() if n>gone_after],gone_upto=max([0,*s.gone[c].values()]),removed=list(s.removed),hole=after+1<floor and after<s.no[c])
    def ack(s,ph,c,no):
        s.got[(ph.d,c)]=max(s.got.get((ph.d,c),0),no); low=min(s.got.get((p.d,c),0) for p in s.phones)
        for n in [n for n in s.ev[c] if n<=low]: del s.ev[c][n]
    def file_ack(s,ph,c,no):
        w=s.wait.get((c,no))
        if w: w['need'].discard(ph.d); 
        if w and not w['need']: s.wait.pop((c,no))
CH=['c1','c2']
LOST=set()
def sync(sv,ph,rounds=1):
    for _ in range(rounds):
        for (mid,b,at) in ph.q('select id,body,created from outbox order by created'):
            o=M.json.loads(b); data=None
            if o['print']:
                st=ph.q('select state from files where print=?',o['print'])
                if st and st[0][0]=='here': data=open(ph.path(o['print']),'rb').read()
            n=sv.push(ph.person,o,mid,data,at); ph.step('sent, answer not here yet')
            if n==-1: ph.db.execute("update messages set state='refused' where id=?",(mid,)); ph.db.execute('delete from outbox where id=?',(mid,))
            elif n is None: LOST.add((ph.d,mid)); ph.db.execute("update messages set state='refused' where id=?",(mid,)); ph.db.execute('delete from outbox where id=?',(mid,))
            else: ph.sent(mid,n)
        for c in CH:
            h=ph.q('select after_no,gone_after from chats where id=?',c); a,g=h[0] if h else (0,0)
            r=sv.pull(c,a,g)
            if r['hole']: ph.holes=getattr(ph,'holes',0)+1
            r.pop('hole'); ph.server_ack=lambda c,n: sv.ack(ph,c,n)
            ph.apply(c,r); ph.step('saved, not acked'); sv.ack(ph,c,ph.q('select after_no from chats where id=?',c)[0][0])
        ph.finish_removals()
        try: ph.fetch(lambda ph,c,n: sv.wait.get((c,n),{}).get('data') if sv.wait.get((c,n)) else None)
        except Full: pass
        for (c,n,k) in ph.q('select * from to_ack'): sv.file_ack(ph,c,n); ph.step('file acked, not noted'); ph.db.execute('delete from to_ack where chat_id=? and no=?',(c,n))
def story(seed,R,base,feature):
    rnd=random.Random(seed); bad=set(); pc=.06 if 'crash' in feature else 0; box={'on':True}
    def fault(p,name):
        if box['on'] and rnd.random()<pc: p.where=name; raise Crash(name)
    sv=Server(R); ps=[Phone(f'{base}/{seed}_{i}',R,fault,f'u{i}') for i in range(3)]; sv.phones=ps
    box['on']=False; [p.open() for p in ps]; box['on']=True; n=0; made={}; stats=collections.Counter(); erased=collections.defaultdict(set)
    datas=[bytes([65+i])*rnd.randint(5,30) for i in range(6)]
    def restart(p,why):
        p.die(); stats[why]+=1; box['on']=False; p.free=10**9 if rnd.random()<.7 else p.free; p.open(); box['on']=True
    hid=collections.defaultdict(set); empty=set(); recs={}; pressed=set(); cancelled=set(); done=set()
    for step in range(rnd.randint(25,70)):
        p=rnd.choice(ps); a=rnd.random(); op=None
        try:
            if a<.40:
                n+=1; mid=f'm{n}'; d=rnd.choice(datas) if rnd.random()<.55 else None; op=('compose',mid)
                x=p.compose(rnd.choice(CH),mid,f'words {n}',d,f'name{n}',at=n,source=f'g{datas.index(d)}' if d and rnd.random()<.5 else None)
                if not d or x: made[mid]=p
                if d and x: erased[p.d].discard(x)
            elif a<.47:
                m=p.q("select id from messages where sender=? and gone=0 and state in('sent','got')",p.person)
                if m: sv.delete(p.person,rnd.choice(m)[0])
            elif a<.53:
                f=p.q("select print from files where state='here'")
                if f: op=('erase',rnd.choice(f)[0]); p.erase(op[1])
            elif a<.55:
                f=p.q("select print from files where state='here'")
                if f: sv.club_remove(rnd.choice(f)[0],rnd.random()<.5)
            elif a<.59: p.nightly()
            elif a<.62: restart(p,'closed normally')
            elif a>.86 and a<.89 and 'hide' in feature:
                m=p.q("select id from messages where gone=0 and state in('sent','got')")
                if m: op=('hide',rnd.choice(m)[0]); p.hide(op[1]); hid[p.d].add(op[1])
            elif a>.90 and 'voice' in feature:
                dr=[x for x,_ in p.q("select id,state from drafts where state='ready'")]
                if dr and rnd.random()<.75:
                    d=rnd.choice(dr); n+=1
                    if rnd.random()<.75: op=('compose',d); pressed.add(d); p.voice_send(d,d,n)
                    else: cancelled.add(d); p.voice_cancel(d)
                else:
                    n+=1; d=f'v{n}'; fr=rnd.randint(1,18); call=rnd.randint(0,11) if rnd.random()<.3 else None
                    recs[d]=p; p.record(d,rnd.choice(CH),fr,call); done.add(d); (not os.path.getsize(p.vp(d))) and empty.add(d)
            elif a<.65 and 'full' in feature: p.free=rnd.choice([0,20,60]); stats['phone full']+=1
            elif a<.68 and 'full' in feature:
                pc_=p.q('pragma page_count')[0][0]; p.db.execute(f'pragma max_page_count={pc_}'); stats['database full']+=1
                try: sync(sv,p)
                finally:
                    try: p.db.execute('rollback')
                    except Exception: pass
                    p.db.execute('pragma max_page_count=1000000')
            elif a<.71 and 'damage' in feature:
                p.close()
                with open(p.d+'/chat.db','r+b') as h:
                    sz=os.path.getsize(p.d+'/chat.db')
                    for _ in range(3): h.seek(rnd.randrange(0,sz//4096)*4096); h.write(os.urandom(4096))
                    if rnd.random()<.5: h.seek(0); h.write(os.urandom(100))
                restart(p,'damaged')
            else: sync(sv,p)
        except Crash as e:
            restart(p,'killed: '+str(e))
            if op and op[0]=='compose' and p.q('select 1 from messages where id=?',op[1]): made[op[1]]=p
            if op and op[0]=='erase' and p.where!='x' and os.path.exists(p.path(op[1])) and p.where in('marked erasing','before deleting a file','file deleted, record not yet'): bad.add('an erased file came back')
        except Full: stats['picture not saved, phone full']+=1
        except sqlite3.OperationalError as e:
            if 'full' not in str(e): raise
            stats['write refused, database full']+=1; restart(p,'after a full database')
        except sqlite3.IntegrityError as e: bad.add('record clash: '+str(e)); restart(p,'clash')
    box['on']=False
    for p in ps: p.free=10**9; p.die(); p.open()
    for _ in range(40):
        for p in ps:
            try: sync(sv,p)
            except (sqlite3.Error,Full) as e: bad.add('stuck: '+str(e)[:50])
    for p in ps:
        rows={i:(b,g,s) for i,b,g,s in p.q('select id,body,gone,state from messages')}
        for mid,(c,b,f) in sv.sent.items():
            if mid not in rows: bad.add('a message is missing on a phone')
            elif mid in sv.gone[c] and rows[mid][0] is not None: bad.add('shows a message deleted for everyone')
            elif mid in hid[p.d]:
                if rows[mid][0] is not None: bad.add('a message I deleted came back')
            elif mid not in sv.gone[c] and rows[mid][1]!=2 and rows[mid][0]!=b: bad.add('wrong words')
        for mid,q in made.items():
            if q is p and mid not in rows: bad.add('own message vanished')
        if p.q('select 1 from outbox'): bad.add('a message never left')
        disk=set(os.listdir(p.d+'/files')); st=dict(p.q('select print,state from files'))
        for x in disk:
            if pr(open(p.path(x),'rb').read())!=x: bad.add('a broken file in the folder')
            if st.get(x)!='here': bad.add('a file with no record')
            if x in sv.blocked: bad.add('a file the club removed for good is still there')
        for x,s in st.items():
            if s=='here' and x not in disk: bad.add('a record with no file')
            if s in('erasing','removing'): bad.add('a removal never finished')
        dr=dict(p.q('select id,state from drafts')); vf=set(os.listdir(p.d+'/voice'))
        vs=collections.Counter(b.split()[1] for (b,) in p.q("select body from messages where body like 'voice %'"))
        for d,q in recs.items():
            if vs[d]>1: bad.add('a voice message twice')
            if vs[d] and d not in pressed: bad.add('a voice message nobody sent')
            if d in cancelled-pressed and (vs[d] or d in dr or (q is p and d in vf)): bad.add('a cancelled recording is still there')
            if q is p and d in done and d not in cancelled|pressed and d not in dr and os.path.exists(p.vp(d)): bad.add('a recording nobody can find')
            if q is p and d in done and d not in cancelled|pressed and d not in dr and d not in vf and d not in empty: bad.add('a finished recording was lost')
            if q is p and d in pressed and d not in cancelled and not vs[d] and d not in dr and d not in empty and not hid[p.d] and not any(b=='voice '+d for _,b,_ in sv.sent.values()): bad.add('Send was pressed, and the voice message is in no chat')
            if q is p and vs[d] and d in dr: bad.add('sent and still offered as unsent')
        for d,s in dr.items():
            b=open(p.vp(d),'rb').read() if d in vf else b''
            if s!='ready' or not b or len(b)%10: bad.add('a broken unsent recording')
            if len(b)>120: bad.add('longer than 2 minutes')
        for x in disk:
            b=open(p.path(x),'rb').read()
            if b[:2]==b'\xff\xf1' and (len(b)%10 or len(b)>120): bad.add('a broken voice file')
        if vf-set(dr): bad.add('recording files left over')
        if os.listdir(p.d+'/tmp'): bad.add('half files left')
        for mid,x in p.q("select l.message_id,l.print from file_links l"):
            if st.get(x)=='waiting': bad.add('a file never arrived')
        if p.q('select body from messages where body is not null group by body having count(*)>1'): bad.add('a message twice')
        stats['rebuilt']+=p.rebuilt; stats['holes']+=getattr(p,'holes',0)
        p.close()
    if any(d.startswith(f'{base}/{seed}_') for d,_ in LOST): bad.add('a picture or voice message could not be sent: its file is gone')
    if any(sv.ev.values()): bad.add('server still holds messages')
    if sv.wait: bad.add('server still holds files')
    for p in ps: p.close(); shutil.rmtree(p.d,ignore_errors=True)
    return bad,stats
def run(N,features,off=(),first=100000):
    base=tempfile.mkdtemp(prefix='chat-trial-',dir='/dev/shm' if os.path.isdir('/dev/shm') else None)
    c=collections.Counter(); st=collections.Counter(); wrong=0; example={}
    for i in range(first,first+N):
        r,s=story(i,RULES-set(off),base,features.split('+')); wrong+=bool(r); c.update(r); st.update(s)
        for x in r: example.setdefault(x,i)
    shutil.rmtree(base,ignore_errors=True); LOST.clear()
    print(f"{features}, {'without '+', '.join(off) if off else 'all rules on'}: {N-wrong} of {N} right")
    for k,v in c.most_common(): print(f'     {v} {k} (first in story {example[k]})')
    return st
if __name__=='__main__':
    N=int(sys.argv[1]) if len(sys.argv)>1 else 200
    A='hide+voice+crash'
    if len(sys.argv)>2 and sys.argv[2]=='rules':                       # switch off one rule at a time
        for r in ('startup_check','file_first','ack_after_commit','frames','no_erase_while_sending','one_transaction','removal_once','copy_not_move','strip_waiting','say_not_needed','ack_all_pointers','erase_marks'): run(N,A,[r])
        for r in ('journal','acts_in_journal','redo','one_id'): run(N,A+'+damage',[r])
    elif len(sys.argv)>2: run(N,sys.argv[2],sys.argv[3].split(',') if len(sys.argv)>3 else ())
    else:
        for f in ('hide+voice',A,A+'+full',A+'+full+damage'): run(N,f)
