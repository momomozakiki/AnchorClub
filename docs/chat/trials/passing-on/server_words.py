"""NOT the design: the other way, words kept on the server for 12 months (docs/chat/checks.md, section 7).
Random check of the catch-up rules. Server + lossy network + several devices.
RULES: 'v1' = the first plan, 'v2' = the improved plan. Same random story for both."""
import os, sys
if os.environ.get('PYTHONHASHSEED') != '0':                       # same stories on every run and every computer
    import subprocess; sys.exit(subprocess.call([sys.executable, *sys.argv], env={**os.environ, 'PYTHONHASHSEED': '0'}))
import random, sys, collections
PAGE=8; RESET_GAP=20
class Server:
    def __init__(s): s.msgs={}; s.last_seq=0; s.change=0; s.keep_from=1; s.people={}; s.stay=0
    def join(s,p,undo=False):
        s.stay+=1; s.people[p]=dict(stay=s.stay,from_seq=s.last_seq,read=s.last_seq); s.bump()
    def leave(s,p): s.people.pop(p,None); s.bump()
    def bump(s): s.change+=1; return s.change
    def send(s,p,mid,text):
        m=s.msgs.get(mid)
        if m: return dict(ok=m['by']==p)
        if p not in s.people: return dict(ok=False,refused=True)
        s.last_seq+=1; s.msgs[mid]=dict(id=mid,seq=s.last_seq,ch=s.bump(),by=p,body=text,gone=False); return dict(ok=True)
    def edit(s,mid,t):
        m=s.msgs[mid]
        if not m['gone']: m['body']=t; m['ch']=s.bump()
    def delete(s,mid): m=s.msgs[mid]; m['body']=None; m['gone']=True; m['ch']=s.bump()
    def expire(s,upto):
        for k in [k for k,m in s.msgs.items() if m['seq']<=upto]: del s.msgs[k]
        s.keep_from=max(s.keep_from,upto+1); s.bump()
    def start(s,p): return max(s.people[p]['from_seq']+1,s.keep_from)
    def visible(s,p): return sorted((dict(m) for m in s.msgs.values() if m['seq']>=s.start(p)),key=lambda m:m['seq'])
    def sync(s,p,after,stay,v):
        if p not in s.people: return dict(out=True)
        me=s.people[p]; vis=s.visible(p)
        if v=='v1':
            ch=sorted((m for m in vis if m['ch']>after),key=lambda m:m['ch'])[:PAGE]
            more=sum(m['ch']>after for m in vis)>PAGE
            return dict(items=ch,change=ch[-1]['ch'] if more else s.change,more=more)
        n=0 if after is None else sum(m['ch']>after for m in vis)
        if after is None or stay!=me['stay'] or after>s.change or n>RESET_GAP:
            return dict(reset=True,items=vis[-PAGE:],change=s.change,stay=me['stay'],start=s.start(p),more=False)
        ch=sorted((m for m in vis if m['ch']>after),key=lambda m:m['ch'])[:PAGE]
        return dict(items=ch,change=ch[-1]['ch'] if n>PAGE else s.change,stay=me['stay'],start=s.start(p),more=n>PAGE)
    def older(s,p,before):
        if p not in s.people: return dict(out=True)
        vis=[m for m in s.visible(p) if m['seq']<before]
        return dict(items=vis[-PAGE:],change=s.change,stay=s.people[p]['stay'],start=s.start(p),before=before)
class Device:
    def __init__(d,p,v): d.p=p; d.v=v; d.wipe(); d.outbox=[]; d.flight=[]
    def wipe(d): d.m={}; d.last=0 if d.v=='v1' else None; d.stay=None; d.start=1; d.lo=None
    def oldest(d): return min((m['seq'] for m in d.m.values()),default=None)
    def merge(d,items,all=True):
        for x in items:
            o=d.m.get(x['id'])
            if o is None or x['ch']>=o['ch']: d.m[x['id']]=x
    def on_sync(d,r,asked=0):
        if r.get('out'): d.wipe(); d.outbox=[]; return
        if d.v=='v1': d.merge(r['items']); d.last=max(d.last,r['change']); return
        if asked!=0 and asked!=d.stay: return                                     # an answer to an earlier question
        if r.get('reset'):
            d.m={}; d.last=None
            d.lo=r['items'][0]['seq'] if len(r['items'])==PAGE else r['start']
        d.merge([m for m in r['items'] if m['seq']>=d.lo or not WINDOW]); d.stay=r['stay']; d.start=r['start']; d.last=r['change'] if d.last is None else max(d.last,r['change'])
        d.m={k:m for k,m in d.m.items() if m['seq']>=d.start}
    def on_older(d,r,asked_stay):
        if r.get('out'): d.wipe(); return
        if d.v=='v1': d.merge(r['items']); return
        if r['stay']!=d.stay or asked_stay!=d.stay or d.last is None or r['before']!=d.lo: return     # an answer from an earlier stay
        d.merge(r['items']); d.lo=min(d.lo,r['items'][0]['seq'] if len(r['items'])==PAGE else r['start'])
        if FIX_OLDER: d.last=min(d.last,r['change'])                              # catch up again from the older page's moment
        d.m={k:m for k,m in d.m.items() if m['seq']>=max(d.start,r['start'])}
def full_sync(s,d):
    for _ in range(400):
        r=s.sync(d.p,d.last,d.stay,d.v); d.on_sync(r)
        if r.get('out') or not r['more']: return
FIX_OLDER=True; WINDOW=True
def story(seed,v):
    R=random.Random(seed); s=Server(); ps=['a','b','c']; [s.join(p) for p in ps]
    ds=[Device('a',v),Device('a',v),Device('b',v),Device('c',v)]; n=0; tries=collections.Counter(); pend=[]
    for step in range(R.randint(30,160)):
        a=R.random(); d=R.choice(ds)
        if a<.33:
            n+=1; mid=f'm{n}'; d.outbox.append((mid,f't{n}'))
        if a<.55 and d.outbox:                                  # try to send; answer may be lost, or sent twice
            mid,t=R.choice(d.outbox)
            if R.random()<.8:
                r=s.send(d.p,mid,t)
                if R.random()<.7: d.outbox=[o for o in d.outbox if o[0]!=mid]
        elif a<.62 and s.msgs: s.edit(R.choice(list(s.msgs)),f'e{step}')
        elif a<.69 and s.msgs: s.delete(R.choice(list(s.msgs)))
        elif a<.72 and s.last_seq>3: s.expire(R.randint(1,max(1,s.last_seq//2)))
        elif a<.75: s.leave(R.choice(ps))
        elif a<.79:
            p=R.choice(ps)
            if p not in s.people: s.join(p)
        elif a<.90: pend.append((d,'sync',s.sync(d.p,d.last,d.stay,v),d.stay))
        elif d.oldest(): pend.append((d,'older',s.older(d.p,d.oldest() if d.v=='v1' or d.lo is None else d.lo),d.stay))
        while pend and R.random()<.5:                           # answers come back late and in any order
            d2,k,r,st=pend.pop(R.randrange(len(pend)))
            if k=='sync': d2.on_sync(r,st)
            else: d2.on_older(r,st)
    for d2,k,r,st in pend: d2.on_sync(r,st) if k=='sync' else d2.on_older(r,st)
    bad=set()
    for d in ds:
        for mid,t in list(d.outbox): s.send(d.p,mid,t)
    for d in ds:
        full_sync(s,d)
        if d.p not in s.people:
            if d.m: bad.add('still shows a chat the person left')
            continue
        view=sorted(d.m.values(),key=lambda m:m['seq']); vis=s.visible(d.p)
        lo=(view[0]['seq'] if view else s.last_seq+1) if v=='v1' or not WINDOW else max(d.lo,s.start(d.p))
        truth=[m for m in vis if m['seq']>=lo]
        vi={m['id']:m for m in vis}
        for m in view:
            if m['id'] not in vi: bad.add('keeps a message that was deleted for good or is from before a rejoin')
            elif m['body']!=vi[m['id']]['body']: bad.add('shows old words of an edited or deleted message')
        if [m['id'] for m in truth if m['id'] not in d.m]: bad.add('has a hole: a message is missing')
        if not view and vis: bad.add('shows nothing though there are messages')
    if len({m['seq'] for m in s.msgs.values()})!=len(s.msgs): bad.add('same number twice')
    return bad
if __name__=='__main__':
    N=int(sys.argv[1]) if len(sys.argv)>1 else 500
    for name,v,f,w in [('first plan','v1',False,False),('improved, without the loaded-part rule','v2',True,False),('improved, without the older-page rule','v2',False,True),('improved plan','v2',True,True)]:
        FIX_OLDER=f; WINDOW=w; c=collections.Counter(); b=0
        for i in range(N):
            r=story(i,v); b+=bool(r); c.update(r)
        print(f'{name}: {N-b} of {N} stories end right'); [print('   ',k,x) for k,x in c.most_common()]
