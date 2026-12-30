# Both live, straight to the servers: clicks both ways, cable out and back, sync keeps the running timer
import sys,time; sys.path.insert(0,sys.argv[2])
from pair import *
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
P=Pair(R,T+'/d2',3340,[mk(1,'One'),mk(2,'Two'),mk(3,'Three')],[{'id':1,'name':'S'}]); A,B=P.a,P.b
def click(m,i,run,e=0):
    t=[t for t in m.call('timers') if t['id']==i][0]; k=m.call('session',{})['session_key']
    return m.call('live',{'timer':t,'elapsed':e,'isRunning':run,'session_key':k,'changed':True,'session':{'order':[],'open':[],'selected':i,'cleared':False,'run':{str(i):{'e':e,'r':run,'p':not run,'c':None}}}})
L=lambda m:(lambda l:((l['timer'] or {}).get('name'),l['isRunning'],l['elapsed']))(m.call('live')); w=lambda s=.6:time.sleep(s); names=lambda m:sorted(t['name'] for t in m.call('timers'))
try:
    w(1.2); B.call('link/live',{'on':True}); w(); click(A,1,True,5); w(); ok('A to B',L(B)[:2]==('One',True) and abs(L(A)[2]-L(B)[2])<.15,(L(A),L(B))); click(B,2,False,3); w(); ok('B to A',L(A)[0]=='Two' and L(A)[2]==3)
    click(A,1,True,0); w(); P.cable=False; w(.5); t0=L(B)[2]; time.sleep(1); ok('no cable: both go on',.9<L(B)[2]-t0<1.2 and L(A)[1]); click(A,3,True); w(.8); click(B,2,False,9); w(); ok('apart',L(A)[0]=='Three' and L(B)[0]=='Two'); P.cable=True; w(1.8); ok('cable back: latest click wins',L(A)[0]==L(B)[0]=='Two',(L(A),L(B)))
    A.call('timers',{'name':'New','duration_seconds':60,'type':'countdown','position':'middle-center'}); w(1.4); ok('never copied by itself','New' not in names(B) and A.call('session',{})['link']['news']=='mine'); click(B,1,True,100); w(); A.call('link/send',{}); w(1.5); ok('sent',names(A)==names(B)); ok('running timer went on',L(B)[:2]==('One',True) and 101<L(B)[2]<104,L(B)); ok('done said',A.call('session',{})['link']['push']=='done')
    # a new slide with the same number on both Macs
    A.call('timers',{'name':'XA','duration_seconds':60,'type':'countdown','position':'middle-center'}); B.call('timers',{'name':'XB','duration_seconds':60,'type':'countdown','position':'middle-center'}); w(1.2); xb=[t['id'] for t in B.call('timers') if t['name']=='XB'][0]; click(B,xb,True,1); w(); ok('other slide with that number is not shown',L(A)[0]=='One',L(A)); A.call('link/send',{}); w(1.4); ok('refused: B shows it','XB' in names(B) and 'would be removed' in A.call('session',{})['link']['push'],A.call('session',{})['link']['push'])
    A.call('link/live',{'on':False}); w(); click(A,2,True); w(); ok('standby cut off',L(B)[0]=='XB'); r=A.call('link/fetch',{}); w(); ok('get on standby keeps its screen',L(A)[0]=='Two' and names(A)==names(B),(L(A),r.get('error'))); A.call('link/live',{'on':True}); ok('live: joins in the same moment',L(A)[:2]==('XB',True) and abs(L(A)[2]-L(B)[2])<.3,(L(A),L(B)))
    B.proc.terminate(); w(.3); ok('A runs on without B',A.call('live')['isRunning'])
except urllib.error.URLError as e: ok('server answers',False,e)
finally: P.stop()
print(open(T+'/d2/a/err.txt').read()[-300:]); print('fails',f)
