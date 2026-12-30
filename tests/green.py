import sys,time,json,subprocess,os,shutil
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/gr'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3286/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
mk=lambda i,n,**k:{'id':i,'name':n,'duration_seconds':300,'type':'countdown','service_id':1,**k}
json.dump({'timers':[mk(1,'Live, running'),mk(2,'Sermon',highlight='teal'),mk(3,'Stopped'),mk(4,'Paused',highlight='pink'),mk(5,'Big',inset_id=6),mk(6,'Small'),mk(7,'Over',duration_seconds=2,count_over=1),mk(8,'Nearly done')],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3286','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1300,'height':1300}); g.on('pageerror',lambda e:er.append(str(e))); g.goto(U); g.wait_for_timeout(800)
    g.evaluate("selectTimer(1);[1,2,4,6,7,8].forEach(i=>startTimer(i));pauseTimer(4);runtime[8].elapsedBase=250;renderAll()"); g.wait_for_timeout(3490)
    M="""()=>{const L=c=>{const f=c.match(/[\\d.]+/g).slice(0,3).map(v=>{v/=255;return v<=.03928?v/12.92:((v+.055)/1.055)**2.4});return .2126*f[0]+.7152*f[1]+.0722*f[2]};
      return Object.fromEntries([...document.querySelectorAll('#control-rows .control-row')].map(r=>{const e=r.querySelector('.row-state span'),c=getComputedStyle(e),p=r.querySelector('.row-icons .icon-btn'),a=L(c.color),z=L(c.backgroundColor);return [r.dataset.id,{run:r.classList.contains('running'),badge:c.backgroundColor,pause:getComputedStyle(p).backgroundColor,contrast:+((Math.max(a,z)+.05)/(Math.min(a,z)+.05)).toFixed(1),h:Math.round(r.getBoundingClientRect().height*10)/10}]}))}"""
    look=g.evaluate(M); print(look); G='rgb(21, 128, 61)'; N='rgba(0, 0, 0, 0)'; ok('green badge exactly when running, red when over time',{k:v['badge'] for k,v in look.items()}=={'1':G,'2':G,'3':N,'4':N,'5':N,'6':G,'7':'rgb(185, 28, 28)','8':G},look); ok('green pause button exactly when running',all((v['pause']==G)==v['run'] for v in look.values()),look); ok('badge easy to read',all(v['contrast']>=4.5 for v in look.values() if v['run']),look); g.screenshot(path=T+'/gr.png',clip={'x':900,'y':0,'width':400,'height':1300})
    h=look['2']['h']; g.evaluate("pauseTimer(2)"); g.wait_for_timeout(200); n=g.evaluate(M)['2']; ok('gone at once on pause, and the row does not move',n['badge']==N and n['h']==h,(h,n)); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
