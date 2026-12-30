# Two Macs: two servers, and what ProPre2.0.app does between them (it carries the messages)
import subprocess,os,json,time,threading,urllib.request,shutil
class Mac:
    def __init__(s,R,d,port,name):
        s.p=port; s.name=name; s.d=d; os.makedirs(d,exist_ok=True); s.R=R; s.key=''
        s.proc=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(port),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/link.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL,stderr=open(d+'/err.txt','w'))
    def call(s,path,body=None,ok=True):
        r=urllib.request.Request(f'http://127.0.0.1:{s.p}/api/{path}',data=None if body is None else json.dumps(body).encode(),headers={'Content-Type':'application/json'})
        try: return json.load(urllib.request.urlopen(r,timeout=5))
        except urllib.error.HTTPError as e: return {'error':json.load(e).get('error'),'code':e.code}
class Pair:
    def __init__(s,R,T,port,timers,services,timersB=None):
        shutil.rmtree(T,ignore_errors=True); os.makedirs(T)
        for n,t in(('a',timers),('b',timersB or timers)):
            os.makedirs(f'{T}/{n}'); json.dump({'timers':t,'services':services,'version':'5.aaaaaaaaaaaa'} if timersB is None else {'timers':t,'services':services},open(f'{T}/{n}/timers.json','w'))
        s.a=Mac(R,T+'/a',port,'Main'); s.b=Mac(R,T+'/b',port+1,'Backup'); time.sleep(.9); s.cable=True; s.on=True
        code=s.a.call('link/start',{})['code']; s.b.call('link/join',{'code':code}); s.err=None
        s.t=threading.Thread(target=s.run,daemon=True); s.t.start()
    def run(s):
        mail={s.a:None,s.b:None}; beat=0
        while s.on:
            now=time.time(); b=now-beat>1
            if b: beat=now
            for me,other in((s.a,s.b),(s.b,s.a)):
                m=mail[me]; mail[me]=None
                r=me.call('link/exchange',{'status':{'connected':s.cable,'wired':s.cable,'name':other.name},'message':m if s.cable else None,'key':me.key,'beat':b})
                if 'error' in r: s.err=r
                me.key=r.get('key','')
                if r.get('message'): mail[other]=r['message']
            time.sleep(.03)
    def stop(s): s.on=False; time.sleep(.1); s.a.proc.terminate(); s.b.proc.terminate()
def mk(i,n,**k): return {'id':i,'name':n,'uid':'%016x'%i,'duration_seconds':600,'type':'countdown','service_id':1,'size':'large','position':'middle-center','colour':'white','show_title':0,**k}
