import subprocess,json,urllib.request,time,os,sys,shutil
R,T=sys.argv[1:3]; D=T+'/pair'; shutil.rmtree(D,ignore_errors=True); A,B=3111,3112; fails=0
def call(p,path,b=None):
    q=urllib.request.Request(f'http://127.0.0.1:{p}/api/{path}',data=None if b is None else json.dumps(b).encode(),headers={'Content-Type':'application/json'})
    try: return json.load(urllib.request.urlopen(q,timeout=3))
    except urllib.error.HTTPError as e: return json.load(e)
def srv(p):
    d=f'{D}/{p}'; os.makedirs(d,exist_ok=True); os.path.exists(d+'/timers.json') or open(d+'/timers.json','w').write('{"timers":[]}')
    return subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(p),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/link.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL)
box={A:None,B:None}; seenmsg=[]; NAME={A:'FOH Mac',B:'Stage Mac'}; up=[False]
def restart():
    global ps
    [p.terminate() for p in ps.values()]; [p.wait() for p in ps.values()]; ps={p:srv(p) for p in(A,B)}; time.sleep(.9); up[0]=False
ps={p:srv(p) for p in(A,B)}; time.sleep(.9)
def relay(n=4):  # like the app: connected only while both sides are on with the same code
    for _ in range(n):
        s={p:call(p,'link/exchange',{'beat':False,'key':'x','status':{'wired':True,'connected':up[0],'name':NAME[B if p==A else A] if up[0] else ''}}) for p in(A,B)}
        up[0]=all(x['on'] for x in s.values()) and s[A]['code']==s[B]['code']
        if not up[0]: box[A]=box[B]=None; continue
        for me,ot in((A,B),(B,A)):
            r=call(me,'link/exchange',{'beat':True,'status':{'wired':True,'connected':True,'name':NAME[ot]},**({'message':box[me]} if box[me] else {})}); box[me]=None
            if 'message' in r: box[ot]=r['message']; seenmsg.append((me,r['message']))
L=lambda p:call(p,'session',{})['link']
def ok(n,c,x=''):
    global fails; fails+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:900])
two=lambda:(L(A),L(B)); paired=lambda:L(A)['connected'] and L(B)['connected'] and L(A)['live'] and not L(B)['live']
try:
    ok('nothing remembered at first',L(A)['last'] is None and 'error' in call(A,'link/again',{})); code=call(A,'link/start',{})['code']; call(B,'link/join',{'code':code}); relay(); call(B,'link/fetch',{}); relay()
    ok('names remembered',L(A)['last']=={'name':'Stage Mac','same':True} and L(B)['last']['name']=='FOH Mac',two())
    restart(); ok('restart: still linked, says who',L(A)['on'] and L(B)['on'] and L(A)['name']=='Stage Mac',L(A)); relay(); ok('restart pairs by itself, same roles',paired(),two())
    call(B,'link/leave',{}); seenmsg.clear(); relay(); b,a=L(B),L(A); ok('one unlinked: ready, nothing shared',not b['on'] and b['near'] and b['last']['name']=='FOH Mac' and a['on'] and not a['connected'] and a['other_off'] and all('timers' not in m for w,m in seenmsg if w==B),(a,b))
    n=len(call(B,'timers')); call(A,'timers',{'name':'x','duration_seconds':5,'type':'countdown','position':'middle-center'}); relay(6); ok('stays unlinked, gets no changes',not L(B)['on'] and len(call(B,'timers'))==n)
    call(A,'link/again',{}); relay(); ok('click on the linked one pairs both',paired(),two())
    call(B,'link/leave',{}); relay(5); ok('unlinking after that works',not L(B)['on']); call(B,'link/again',{}); relay(); ok('click on the unlinked one pairs both',paired(),two())
    call(A,'link/leave',{}); call(B,'link/leave',{}); relay(); ok('both unlinked, both ready',L(A)['near'] and L(B)['near'] and not L(A)['on'] and not L(B)['on'],two()); call(A,'link/again',{}); relay(); ok('one click pairs both again',paired(),two())
    call(A,'link/leave',{}); call(B,'link/leave',{}); restart(); relay(); ok('remembered after a restart, stays unlinked',L(A)['last'] and L(A)['near'] and not L(A)['on'] and not L(B)['on'],two()); call(B,'link/again',{}); relay(); ok('and one click still works',paired(),two())
    call(A,'link/leave',{}); call(A,'link/forget',{}); relay(); ok('forget',L(A)['last'] is None and not call(A,'link/exchange',{'status':{}})['on']); call(B,'link/again',{}); relay(); ok('a forgotten Mac cannot be paired by the other',not L(A)['on'] and not L(B)['connected'])
finally: [p.terminate() for p in ps.values()]
print('fails',fails)
