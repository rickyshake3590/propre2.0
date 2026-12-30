import sys,time,json,urllib.request; sys.path.insert(0,sys.argv[2])
from pair import *; from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300],flush=True)
L=[mk(i,f'S{i}') for i in range(1,4)]; P=Pair(R,T+'/d9',3460,L,[{'id':1,'name':'S'}],None); A,B=P.a,P.b
try:
    time.sleep(1); A.call('link/live',{'on':1}); B.call('link/live',{'on':1}); time.sleep(1); key=A.call('remote/pair',{'code':A.call('remote/code',{})['code'],'name':'p'})['key']; do=lambda **k:A.call('remote/do',{'key':key,**k})
    def left(X):
        k=X.call('remote/pair',{'code':X.call('remote/code',{})['code'],'name':'q'})['key'] if X not in keys else keys[X]; keys[X]=k; s=X.call('remote/state',{'key':k}); t=[t for t in s['slides'] if t['id']==1][0]; return round(t['length']-t['e'],2),t['r'],s['shown'],t['length']
    keys={}; do(action='show',id=1); do(action='start',id=1); time.sleep(1.5); a,b=left(A),left(B); ok('linked and running on both',a[1]==b[1]==1 and a[2]==b[2]==1 and abs(a[0]-b[0])<.3,(a,b))
    do(action='time',id=1,by=300); do(action='time',id=1,by=300); time.sleep(1.2); a,b=left(A),left(B); ok('+10 min past its length: the same on the other Mac, running',a[0]>a[3] and b[1]==1 and abs(a[0]-b[0])<.3 and a[3]==b[3],(a,b))
    do(action='time',id=1,to=95); time.sleep(1.2); a,b=left(A),left(B); ok('Set 1:35: the same',92<b[0]<=95 and b[1]==1 and abs(a[0]-b[0])<.3,(a,b))
    do(action='pause',id=1); do(action='time',id=1,by=60); time.sleep(1.2); a,b=left(A),left(B); ok('paused and +1: the same, waiting',a[1]==b[1]==0 and abs(a[0]-b[0])<.05 and b[0]>140,(a,b))
    A.call('remote/save',{'key':key,'id':1,'duration_seconds':777}); time.sleep(1.5); ok('a new slide length is not copied by itself',left(A)[3]==777 and left(B)[3]!=777 ,(left(A),left(B))); ok('and the other Mac still shows the slide',left(B)[2]==1)
finally: P.stop()
print('fails',f)
