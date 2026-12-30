# Slides are never lost: full disk, damaged file, killed while saving, a stuck phone. safet.py REPO T
import sys,time,json,subprocess,os,shutil,urllib.request,signal,socket,glob,random
R,T=sys.argv[1:3]; f=0; pt=3391; d=T+'/sf'; I=T+'/tiny.dmg'; V=T+'/tinyvol'; U=f'http://127.0.0.1:{pt}/api/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
def call(x,b=None,m=None):
    try: return json.load(urllib.request.urlopen(urllib.request.Request(U+x,data=None if b is None else json.dumps(b).encode(),method=m),timeout=6))
    except urllib.error.HTTPError as e: return json.load(e)
def srv(d):
    p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(pt),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/link.json','PROPRE_OUTPUT_DATA':d+'/output.json','PROPRE_REMOTE_DATA':d+'/remote.json','PROPRE_LOG':'1'},stdout=subprocess.DEVNULL,stderr=open(T+'/sf.log','a'))
    for _ in range(60):
        try: call('live'); break
        except Exception: time.sleep(.05)
    return p
names=lambda:sorted(t['name'] for t in call('timers'))
new=lambda n:call('timers',{'name':n,'duration_seconds':60,'type':'countdown','position':'middle-center'})
def good(p):
    try: return len(json.load(open(p))['timers'])
    except Exception as e: return repr(e)[:60]
open(T+'/sf.log','w').close(); subprocess.run(['hdiutil','detach','-quiet','-force',V],stderr=subprocess.DEVNULL); shutil.rmtree(d,ignore_errors=True); os.makedirs(d); os.makedirs(V,exist_ok=True)
if os.path.exists(I): os.remove(I)
subprocess.run(['hdiutil','create','-quiet','-size','2m','-fs','HFS+','-volname','tiny',I],check=True); subprocess.run(['hdiutil','attach','-quiet','-nobrowse','-mountpoint',V,I],check=True)
p=None
try:
    shutil.copy(T+'/fixed.json',V+'/timers.json'); p=srv(V); new('Before'); n=len(names()); ok('saved on the small disk',good(V+'/timers.json')==n)
    with open(V+'/fill','wb',buffering=0) as h:
        try:
            while True: h.write(b'x'*512)
        except OSError: pass
    r=new('On a full disk'); time.sleep(.2); g=good(V+'/timers.json'); ok('full disk: the good file is still whole',g==n,g); o=call('output'); ok('full disk: the dashboard is told',o.get('unsaved') is True,list(o)); ok('full disk: the show goes on',len(names())==n+1)
    os.remove(V+'/fill'); time.sleep(7); ok('space again: saved by itself',good(V+'/timers.json')==n+1 and not call('output').get('unsaved'),good(V+'/timers.json')); p.terminate(); p.wait(); p=srv(V); ok('all slides there after opening again',len(names())==n+1); p.terminate(); p.wait()
    # damaged files
    shutil.copy(T+'/fixed.json',d+'/timers.json'); p=srv(d); new('One'); new('Two'); w=names(); p.kill(); p.wait()
    for what,text in(('empty',''),('half a file',open(d+'/timers.json').read()[:400]),('other rubbish','[1,2]')):
        open(d+'/timers.json','w').write(text); p=srv(d); m=names(); ok(f'damaged ({what}): slides come back',len(m)>=len(w)-1,m); kept=glob.glob(d+'/timers*damaged*'); ok('  the damaged file is kept aside',bool(kept)); new('Two') if 'Two' not in m else 0; p.kill(); p.wait()
    # killed at random moments while saving
    p=srv(d); bad=0
    for i in range(25):
        s=socket.create_connection(('127.0.0.1',pt)); b=json.dumps({'name':f'K{i}','duration_seconds':60,'type':'countdown','position':'middle-center'}).encode(); s.sendall(b'POST /api/timers HTTP/1.1\r\nContent-Length: %d\r\n\r\n'%len(b)+b); time.sleep(random.random()*.006); p.kill(); p.wait(); s.close(); bad+=not isinstance(good(d+'/timers.json'),int); p=srv(d)
    ok('killed 25 times while saving: file always whole',bad==0,bad)
    # phones that ask and never read, or never finish asking
    L=[]
    for i in range(40):
        s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_RCVBUF,1024); s.connect(('127.0.0.1',pt)); s.sendall(b'GET /remote.html HTTP/1.1\r\n\r\n' if i%2 else b'GET /remote'); L.append(s)
    slow=0
    for _ in range(150): t=time.time(); call('live'); slow=max(slow,time.time()-t); time.sleep(.02)
    ok('40 stuck phones do not hold anybody up',slow<.1,slow); print('    slowest answer meanwhile %.0f ms'%(slow*1000)); [s.close() for s in L]
finally:
    if p: p.kill(); p.wait()
    subprocess.run(['hdiutil','detach','-quiet','-force',V])
print('fails',f)
