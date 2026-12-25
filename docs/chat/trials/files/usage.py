"""How much is stored and moved in a year, for four ways of handling files. Made-up club; every number below is an assumption."""
import random, collections, statistics as st, sys, math
def club(seed,files_month,members=200,groups=12,gsize=50,months=12,limits=(3,7,14,30),mix=1):
    R=random.Random(seed)
    kinds=[('opens 8 times a day',.40,1/8),('twice a day',.35,.5),('every 3 days',.15,3),('every 2 weeks',.08,14),('stopped using it',.02,None)]
    cls=[R.choices(kinds,[k[1] for k in kinds])[0] for _ in range(members)]
    G=[R.sample(range(members),gsize) for _ in range(groups)]
    mine=collections.defaultdict(list)
    [mine[p].append(g) for g in range(groups) for p in G[g]]
    size={}; nid=0; lib=collections.defaultdict(list); shared=[]; bykey={}
    phone_one=[set() for _ in range(members)]; phone_all=[0]*members; phone_one_b=[0]*members
    srv_copy=0; srv_one=0; stored=set(); up=dn=dn_all=up_one=0; rec=0; late=collections.Counter(); wait=collections.defaultdict(float); offline=0; act=0
    T=months*30.0; n=int(files_month*months); docs=[ (5+R.lognormvariate(0,1)) for _ in range(40)]
    for i in range(n):
        t=T*i/n; a=R.random(); g=R.randrange(groups); s=R.choice(G[g]); f=None
        if a<.30*mix:                                         # sends on a file they already have, to another chat of theirs
            if phone_one[s]: f=R.choice(sorted(phone_one[s])[-60:]); g=R.choice(mine[s])
        elif a<.40*mix and lib[s]: f=R.choice(lib[s])         # picks the same file from their phone again
        elif a<.50*mix and shared: f=R.choice(shared[-30:])   # someone else has the same document from elsewhere
        if f is None:
            nid+=1; f=nid; doc=R.random()<.2; size[f]=min(10e6,R.lognormvariate(math.log(8e5),1)) if doc else R.uniform(150e3,350e3)
            if doc: shared.append(f)
        lib[s].append(f); z=size[f]; srv_copy+=z; up+=z
        if f not in stored: stored.add(f); srv_one+=z; up_one+=z
        elif f not in phone_one[s]: up_one+=z                    # a stranger's same file is still sent up
        if f not in phone_one[s]: phone_one[s].add(f); phone_one_b[s]+=z
        phone_all[s]+=z; last=0; gone_all=False
        for p in G[g]:
            if p==s: continue
            gap=cls[p][2]; rec+=1; phone_all[p]+=z; dn_all+=z
            if f in phone_one[p]: continue_dl=False
            else: continue_dl=True
            d=None if gap is None else R.expovariate(1/gap)
            if gap is not None: act+=1
            for L in limits:
                if gap is not None and d>L: late[L]+=1
            last=max(last,1e9 if d is None else d)
            if continue_dl and d is not None and d<=limits[-1]: phone_one[p].add(f); phone_one_b[p]+=z; dn+=z
        for L in limits: wait[L]+=z*min(last,L)
    return dict(files=n,distinct=nid,srv_copy=srv_copy,srv_one=srv_one,phone_all=st.mean(phone_all),phone_one=st.mean(phone_one_b),up=up,up_one=up_one,dn_all=dn_all,dn=dn,late={L:late[L]/act for L in limits},wait={L:wait[L]/T for L in limits},rec=rec,peak=0)
def both_online(seed=1,n=4000,days=30,mins=3):
    R=random.Random(seed); W=[.40,.35,.15,.08]; rate=[8,2,1/3,1/14]; miss=0; day1=0
    for _ in range(n):
        a,b=[R.choices(rate,W)[0] for _ in 'ab']; got=None
        for d in range(days):
            A=[R.uniform(480,1380) for _ in range(poisson(R,a))]; B=[R.uniform(480,1380) for _ in range(poisson(R,b))]
            if any(abs(x-y)<mins for x in A for y in B): got=d; break
        miss+=got is None; day1+=got==0
    return miss/n, day1/n
def poisson(R,l):
    L=math.exp(-l); k=0; p=1
    while True:
        p*=R.random()
        if p<=L: return k
        k+=1
M=1e6
for fm in (100,600,3000):
    r=club(7,fm)
    print(f"\n{fm} files a month, one year: {r['files']} sends of {r['distinct']} different files")
    print(f"  on the server: copy each time {r['srv_copy']/M:.0f} MB | one stored file {r['srv_one']/M:.0f} MB | pass on, average waiting: "+', '.join(f'{L} days {w/M:.0f} MB' for L,w in r['wait'].items()))
    print(f"  on an average phone: copy each time {r['phone_all']/M:.0f} MB | one copy {r['phone_one']/M:.0f} MB ({100-100*r['phone_one']/r['phone_all']:.0f}% less)")
    print(f"  downloads a month: every copy {r['dn_all']/12/1e9:.1f} GB | skip what the phone has {r['dn']/12/1e9:.1f} GB ({100-100*r['dn']/r['dn_all']:.0f}% less)")
    print(f"  uploads a month: {r['up']/12/M:.0f} MB, or {r['up_one']/12/M:.0f} MB if the server kept files")
    print('  not fetched in time, people who still use the app:',', '.join(f'{L} days {100*x:.1f}%' for L,x in r['late'].items()))
print('\nBoth phones must be online together (3 minute visits): never within 30 days %.0f%%, on the first day %.0f%%'%tuple(100*x for x in both_online()))
for m in (10,30): print(f'  with {m} minute visits: never %.0f%%, first day %.0f%%'%tuple(100*x for x in both_online(mins=m)))
print('\nHow often a file is sent again changes the saving (600 files a month):')
for name,mix in (('mostly new photos, 20% sent again',.4),('half sent again',1),('notices sent on a lot, 75% sent again',1.5)):
    r=club(7,600,mix=mix); print(f"  {name}: phone {r['phone_all']/M:.0f} to {r['phone_one']/M:.0f} MB a year, {100-100*r['phone_one']/r['phone_all']:.0f}% less")
