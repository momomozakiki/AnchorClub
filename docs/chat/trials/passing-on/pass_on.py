"""The owner's model: messages and files live on each phone; the server only passes them on.
Random stories: lost requests, lost answers, crashes before saving, repeats, phones away for days or months, edits,
deletes, club removals, people removed and added, two phones for one person. Rules can be switched off one at a time."""
import os, sys
if os.environ.get('PYTHONHASHSEED') != '0':                       # same stories on every run and every computer
    import subprocess; sys.exit(subprocess.call([sys.executable, *sys.argv], env={**os.environ, 'PYTHONHASHSEED': '0'}))
import random, sys, collections
WAIT=30
class Server:
    def __init__(s,R): s.R=R; s.t=0; s.no=0; s.ev={}; s.ids={}; s.people={}; s.dev={}; s.gone={}; s.transit={}; s.blocked=set(); s.floor=0
    def devices(s,p=None): return [d for d,x in s.dev.items() if x['p'] in s.people and (p is None or x['p']==p)]
    def add(s,p):
        s.people[p]=s.no
        for d,x in s.dev.items():
            if x['p']==p:
                x['got']=s.no; x['stay']+=1; x['from']=s.no
                for T in s.transit.values(): T['need'].discard(d)
    def new_device(s,d,p): s.dev[d]=dict(p=p,got=s.no,seen=s.t,stay=0,**{'from':s.no})
    def push(s,by,kind,id,body=None,target=None,file=None):
        if id in s.ids and 'same_id_once' in s.R: return dict(ok=True,no=s.ids[id])
        if by not in s.people: return dict(ok=False)
        if file and file[0] in s.blocked: return dict(ok=False)
        s.no+=1; s.ids[id]=s.no; s.ev[s.no]=dict(no=s.no,id=id,kind=kind,by=by,body=body,target=target,file=file and file[0],at=s.t)
        if file: s.transit[s.no]=dict(sha=file[0],data=file[1],need={d for d in s.devices()},at=s.t)
        if kind in('delete','club_remove'):
            s.gone[target]=s.no
            if 'delete_waiting_file' in s.R: s.transit.pop(s.ids.get(target),None)
            for e in s.ev.values():
                if e['id']==target or e['target']==target and e['kind']=='edit':
                    e['body']=None; s.transit.pop(e['no'],None)
        s.trim(); return dict(ok=True,no=s.no)
    def pull(s,d,after,stay,gone_after=0):
        x=s.dev[d]; x['seen']=s.t
        marks={t:n for t,n in s.gone.items() if n>gone_after} if 'keep_delete_marks' in s.R else {}
        if x['p'] not in s.people: return dict(out=True,gone=marks)
        start=max(after,x['from']) ; gap=start<s.floor and start<s.no
        items=[dict(e) for n,e in sorted(s.ev.items()) if n>start][:6]
        return dict(items=items,gap=gap,stay=x['stay'],start=x['from'],gone=marks,upto=items[-1]['no'] if items else s.no)
    def ack(s,d,no): x=s.dev[d]; x['got']=max(x['got'],min(no,s.no)); s.trim()
    def fetch(s,d,no,sha):
        T=s.transit.get(no); x=s.dev[d]
        if not T or 'only_people_in_the_chat' in s.R and (x['p'] not in s.people or no<=x['from']): return None
        return T['data']
    def got_file(s,d,no):
        T=s.transit.get(no)
        if T: T['need'].discard(d); 
        if T and not (T['need'] & set(s.devices())): s.transit.pop(no)
    def trim(s):
        live=[x for d,x in s.dev.items() if x['p'] in s.people and (s.t-x['seen']<WAIT or 'sleepers' not in s.R)]
        low=min([x['got'] for x in live],default=s.no)
        for n in [n for n,e in s.ev.items() if n<=low or ('limit' in s.R and s.t-e['at']>=WAIT)]: 
            if 'remember_ids' not in s.R: s.ids.pop(s.ev[n]['id'],None)
            del s.ev[n]; s.floor=max(s.floor,n)
        for n in [n for n,T in s.transit.items() if s.t-T['at']>=WAIT or not (T['need']&set(s.devices()))]: s.transit.pop(n)
class Phone:
    def __init__(d,name,p): d.n=name; d.p=p; d.after=0; d.msgs={}; d.folder={}; d.out=[]; d.gaps=0; d.want={}; d.stay=0; d.gone_after=0; d.quiet=0; d.last=0; d.fetches=0; d.offered=0
    def apply(d,e):
        if e['kind']=='msg':
            if e['id'] not in d.msgs or 'x' : d.msgs.setdefault(e['id'],dict(no=e['no'],by=e['by'],body=e['body'],file=e['file']))
            if e['body'] is None: d.msgs[e['id']].update(body=None,file=None)
            elif e['file']:
                d.offered+=1
                if e['file'] not in d.folder: d.want[e['no']]=e['file']
                else: d.have.append(e['no'])
        elif e['target'] in d.msgs:
            m=d.msgs[e['target']]
            if e['kind']=='edit' and m['body'] is not None and e['body'] is not None and m['by']==e['by']: m['body']=e['body']
            if e['kind'] in('delete','club_remove'): m.update(body=None,file=None); d.want.pop(m['no'],None)
    have=None
def marks(d,r):
    for t,n in r['gone'].items():
        if t in d.msgs: d.want.pop(d.msgs[t]['no'],None); d.msgs[t].update(body=None,file=None)
    d.gone_after=max([d.gone_after,*r['gone'].values()])
def pull(s,d,R,crash=False,lost=False):
    r=s.pull(d.n,d.after,d.stay,d.gone_after)
    if lost: return True
    if r.get('out'): d.out=[]; d.want={}; marks(d,r); return False
    if 'ack_after_save' not in s.R: s.ack(d.n,r['upto'])
    if crash: return True                                       # the app died before it saved anything
    d.have=[]
    if r['gap'] and s.t-d.last>=WAIT: d.gaps+=1
    elif r['gap'] and d.last>=0 and s.dev[d.n]['from']<=d.after: d.early=True
    d.stay=r['stay']
    for e in r['items']: d.apply(e)
    marks(d,r)
    d.after=max(d.after,r['upto']); s.ack(d.n,d.after)
    d.quiet=max(d.quiet,s.t-d.last)
    if d.after>=s.no: d.last=s.t
    for no in d.have: s.got_file(d.n,no)
    return bool(r['items'])
def fetch(s,d,bad=None):
    for no,sha in list(d.want.items()):
        if sha in d.folder and 'look_first' in s.R: d.want.pop(no); s.got_file(d.n,no); continue
        data=s.fetch(d.n,no,sha)
        if data is None: d.want.pop(no); d.missed=getattr(d,'missed',0)+1; continue
        if data!=sha and 'check_print' in s.R: d.want.pop(no); s.got_file(d.n,no); continue   # not the file it says it is
        if sha in d.folder and bad is not None: bad.add('two copies of one file on a phone')
        d.folder[sha]=data; d.fetches+=1; d.want.pop(no); s.got_file(d.n,no)
ALL={'remember_ids','only_people_in_the_chat','delete_waiting_file','look_first','same_id_once','ack_after_save','keep_delete_marks','limit','check_print'}
def story(seed,R0):
    R=random.Random(seed); s=Server(R0); bad=set(); P=['a','b','c','d']; ph=[]
    for p in P: s.people[p]=0; s.new_device(p+'1',p); ph.append(Phone(p+'1',p))
    s.new_device('a2','a'); ph.append(Phone('a2','a')); n=0; sent={}; text={}; allowed=collections.defaultdict(set); order=[]; away={}
    for step in range(R.randint(40,160)):
        dt=R.choice([0]*8+[.2,.5,1,3]+([20] if R.random()<.15 else [])); s.t+=dt; s.trim()
        d=R.choice(ph)
        if away.get(d.n,0)>s.t: continue
        if R.random()<.02: away[d.n]=s.t+R.choice([5,40,90]); continue
        a=R.random()
        if a<.28:
            n+=1; f=None
            if R.random()<.4:
                sha=R.choice([f'f{R.randint(1,6)}',f'g{n}']) if R.random()<.7 or not d.folder else R.choice(sorted(d.folder)); d.folder[sha]=sha
                f=(sha,sha if R.random()<.95 else 'evil')
            d.out.append(('msg',f'm{n}',f'words {n}',None,f)); text[f'm{n}']=0
        elif a<.34:
            mine=[k for k,m in d.msgs.items() if m['by']==d.p and m['body']]
            if mine: n+=1; d.out.append(('edit',f'm{n}',f'edited {n}',R.choice(mine),None))
        elif a<.40:
            mine=[k for k,m in d.msgs.items() if m['by']==d.p and m['body']]
            if mine: n+=1; d.out.append(('delete',f'm{n}',None,R.choice(mine),None))
        elif a<.42:
            sh=[k for k,m in d.msgs.items() if m['body']]
            if sh and d.p in s.people: n+=1; s.push(d.p,'club_remove',f'm{n}',None,R.choice(sh)) 
        elif a<.44 and len(s.people)>2: s.people.pop(R.choice(sorted(s.people)))
        elif a<.47:
            p=R.choice(P)
            if p not in s.people: s.add(p); [setattr(x,'after',max(x.after,s.no)) for x in ph if x.p==p and False]
        if d.out and R.random()<.7:
            k=d.out[0]
            if R.random()<.85:                                   # else the request never arrived
                r=s.push(d.p,k[0],k[1],k[2],k[3],k[4])
                if R.random()<.8: d.out.pop(0) if d.out else None   # else the answer was lost, so it is sent again
                if r['ok'] and k[0]=='msg': sent.setdefault(k[1],s.no if r['no']==s.no else r['no'])
        if s.transit and R.random()<.2:                               # someone tries a waiting file by its number
            x=R.choice(ph); no=R.choice(sorted(s.transit)); q=s.dev[x.n]
            if s.fetch(x.n,no,None) and (q['p'] not in s.people or no<=q['from']): bad.add('someone outside the chat, or added later, got a file')
        if R.random()<.5: pull(s,d,R,crash=R.random()<.1,lost=R.random()<.1); 
        if R.random()<.6: fetch(s,d,bad)
    for d in ph:                                                   # everyone comes back and catches up
        while d.out and d.p in s.people: k=d.out.pop(0); s.push(d.p,k[0],k[1],k[2],k[3],k[4])
    for _ in range(80):
        for d in ph: pull(s,d,R); fetch(s,d,bad)
    ref={}
    for d in ph:
        if d.p not in s.people: continue
        nos=[m['no'] for m in d.msgs.values()]
        if len(set(nos))!=len(nos): bad.add('one number used twice')
        words=[m['body'] for m in d.msgs.values() if m['body'] and m['body'].startswith('words')]
        if len(words)!=len(set(words)): bad.add('a message shows twice')
        for k,m in d.msgs.items():
            if k in s.gone and m['body'] is not None: bad.add('still shows a message that was deleted for everyone')
        for f,x in d.folder.items():
            if x!=f: bad.add('a phone kept a file that is not what it says it is')
        if d.gaps==0 and s.dev[d.n]['from']==0:
            miss=[k for k,no in s.ids.items() if k in sent and k not in d.msgs]
            if miss: bad.add('a message was lost with no warning')
    for d in ph:
        if getattr(d,'early',False): bad.add('messages lost on a phone that was never away for long')
    if s.ev: bad.add('the server still holds messages everyone has')
    if s.transit: bad.add('the server still holds a file')
    return bad
if __name__=='__main__':
    N=int(sys.argv[1]) if len(sys.argv)>1 else 500
    for name,r in [('all rules on',ALL)]+[(f'without {x}',ALL-{x}) for x in sorted(ALL)]:
        c=collections.Counter(); b=0
        for i in range(N): x=story(i,r); b+=bool(x); c.update(x)
        print(f'{name}: {N-b} of {N} right'); [print('    ',v,k) for k,v in c.most_common()]
