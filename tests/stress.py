# Thousands of taps from two phones at once with a dashboard and output polling: is it still right, quick, and the same size?
import sys,time,json,subprocess,os,shutil,urllib.request,urllib.error,threading,random
R,T=sys.argv[1:3]; d=T+'/str'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3255/api/'
json.dump({'timers':[{'id':i,'name':f'S{i}','title':'','show_title':0,'duration_seconds':3000,'type':'countdown','service_id':1} for i in range(1,21)],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3255','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL,stderr=open(d+'/err','w')); time.sleep(.8)
slow=[]; bad=[]; n=0
def post(x,b={}):
    global n; t=time.time(); n+=1
    try: r=json.load(urllib.request.urlopen(urllib.request.Request(U+x,data=json.dumps(b).encode(),headers={'Content-Type':'application/json'}),timeout=5))
    except urllib.error.HTTPError as e: r={'code':e.code,**json.load(e)}
    except Exception as e: bad.append(repr(e)); r={}
    slow.append(time.time()-t); return r
rss=lambda:int(subprocess.run(['ps','-o','rss=','-p',str(p.pid)],capture_output=True,text=True).stdout)/1024
keys=[post('remote/pair',{'code':post('remote/code')['code'],'name':'p'})['key'] for _ in range(2)]
post('remote/do',{'key':keys[0],'action':'show','id':20}); post('remote/do',{'key':keys[0],'action':'start','id':20}); t0=time.time(); stop=False
def phone(k,seed):
    r=random.Random(seed); s={}
    while not stop:
        i=r.randint(1,19); a=r.choice(['show','start','pause','restart','time','time','undo','save','state'])
        if a=='state': s=post('remote/state',{'key':k})
        elif a=='save': s=post('remote/save',{'key':k,'id':i,'name':f'N{r.randint(1,99)}'})
        elif a=='undo': s=post('remote/do',{'key':k,'action':'undo','step':str((s.get('undo') or {}).get('n',0))})
        elif a!='show' or r.random()<.3: s=post('remote/do',{'key':k,'action':a,'id':i,**({'by':r.choice([60,-60,300])} if a=='time' else {})})
        time.sleep(.004)
def poll():
    while not stop: post('output/status',{'screens':[],'output':'','fps':60}); urllib.request.urlopen(U+'live').read(); time.sleep(.03)
th=[threading.Thread(target=phone,args=(k,s)) for s,k in enumerate(keys)]+[threading.Thread(target=poll)]
[t.start() for t in th]; time.sleep(15); a=rss(); time.sleep(30); b=rss(); stop=True; [t.join() for t in th]
s=post('remote/state',{'key':keys[0]}); t=[t for t in s['slides'] if t['id']==20][0]; drift=t['e']-(time.time()-t0); slow.sort(); err=open(d+'/err').read()
f=0
for name,c,x in(('nothing dropped',not bad,bad[:3]),('no errors in the server',not err,err[:300]),('the running timer kept its time',abs(drift)<.1,drift),('99% of answers under 50 ms',slow[int(len(slow)*.99)]<.05,slow[int(len(slow)*.99)]),('memory steady',b-a<4,(a,b)),('20 slides still there',len(s['slides'])==20,len(s['slides'])),('file is good',len(json.load(open(d+'/timers.json'))['timers'])==20,0)): f+=not c; print('PASS' if c else 'FAIL',name,'' if c else x)
print(f'{n} requests, slowest {slow[-1]*1000:.0f} ms, memory {a:.1f} -> {b:.1f} MB, drift {drift*1000:.0f} ms'); p.terminate(); print('fails',f)
