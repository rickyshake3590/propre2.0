import sys,time,json,subprocess,os,shutil,urllib.request,urllib.error
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/up'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3277/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300],flush=True)
S=lambda i,n,**k:{'id':i,'name':n,'title':'','show_title':0,'duration_seconds':600,'type':'countdown','service_id':1,**k}
json.dump({'timers':[S(1,'Sermon'),S(2,'Other'),S(3,'Up',type='countup',duration_seconds=0),S(4,'Next',duration_seconds=100,then_id=2)],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
src=open(R+'/server.pl').read(); assert src.count('my $UNDO_SECONDS = 120;')==1
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3277','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/remote.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def post(x,b={}):
    try: return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+x,data=json.dumps(b).encode(),headers={'Content-Type':'application/json'})))
    except urllib.error.HTTPError as e: return {'code':e.code,**json.load(e)}
timers=lambda:{t['id']:t for t in json.load(urllib.request.urlopen(U+'api/timers'))}; z=time.sleep
put=lambda i,b:urllib.request.urlopen(urllib.request.Request(U+f'api/timers/{i}',data=json.dumps(b).encode(),method='PUT',headers={'Content-Type':'application/json'})).read()
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1300,'height':800}); g.goto(U); c=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,has_touch=True,is_mobile=True); h=c.new_page(); h.set_default_timeout(3000); [x.on('pageerror',lambda e:er.append(str(e))) for x in (g,h)]
    h.goto(U+'remote.html#pair='+post('remote/code')['code']); z(1); key=h.evaluate('key'); key2=post('remote/pair',{'code':post('remote/code')['code'],'name':'2'})['key']; st=lambda k=key:post('remote/state',{'key':k}); do=lambda **k:post('remote/do',{'key':key,**k}); T1=lambda i:next(t for t in st()['slides'] if t['id']==i); left=lambda i:T1(i)['length']-T1(i)['e']; mac=lambda i:g.evaluate(f'getDisplayValue(timers.find(t=>t.id=={i}))'); undo=lambda:(h.click('#undo'),z(.6)); near=lambda a,b,d=.5:abs(a-b)<d
    ok('faded at first',h.is_disabled('#undo')); h.click('.slide[data-id="1"] .show'); do(action='start',id=1); z(.6); ok('showing and starting are not steps',h.is_disabled('#undo'))
    t0=time.time(); L=lambda:600-(time.time()-t0); base=left(1)-L(); true=lambda:L()+base
    h.click('#tabs [data-tab=timer]'); h.click('[data-by="300"]'); z(.5); h.click('[data-by="60"]'); z(.6); ok('two steps on',near(left(1),true()+360)); undo(); ok('one back',near(left(1),true()+300),(left(1),true())); ok('says which','+1 min' in h.inner_text('#toast') and 'Undone' in h.inner_text('#toast'),h.inner_text('#toast')); h.screenshot(path=T+'/un1.png'); undo(); ok('both back, as if nothing had happened',near(left(1),true()) and T1(1)['r']==1 and h.is_disabled('#undo'),(left(1),true())); z(.4); ok('Mac the same',near(mac(1),left(1),1.6))
    do(action='time',id=1,to=90); z(.6); undo(); ok('Set time back',near(left(1),true()),(left(1),true()))
    h.click('#tabs [data-tab=slides]'); bx=h.locator('.slide[data-id="1"] .hold').bounding_box(); h.mouse.move(bx['x']+20,bx['y']+20); h.mouse.down(); z(1.2); h.mouse.up(); z(1); ok('restarted by accident',left(1)>597); h.screenshot(path=T+'/un2.png'); undo(); ok('Undo: the sermon time is back, still running',near(left(1),true()) and T1(1)['r']==1,(left(1),true())); ok('it says so on Slides',h.is_visible('#toast') and 'Restart' in h.inner_text('#toast'))
    do(action='pause',id=1); a=left(1); do(action='restart',id=1); undo(); z(.3); ok('paused before: paused again at its time',near(left(1),a,.05) and T1(1)['p']==1,(left(1),a)); do(action='start',id=1); 
    do(action='show',id=2); z(.3); a=left(1); t1=time.time(); do(action='restart',id=1); z(.5); ok('not showing: Restart stops it',T1(1)['r']==0); undo(); ok('Undo: runs again and lost no time',T1(1)['r']==1 and near(left(1),a-(time.time()-t1)) and st()['shown']==2,(left(1),a))
    # not safe any more
    do(action='show',id=4); do(action='start',id=4); do(action='time',id=4,to=20); do(action='time',id=4,by=60); g.wait_for_timeout(300); do(action='time',id=4,to=30); n=st()['undo']['n']; r=do(action='undo',step=str(n)); z(.1); ok('back to 1:20',near(left(4),80,1.5)); g.evaluate("runtime[4].elapsedBase=70; runtime[4].startedAt=performance.now(); renderAll(); 1"); [z(.1) for _ in range(40) if left(4)>12]; r=do(action='undo',step=str(st()['undo']['n'])); ok('less time left than the undo takes: refused, no jump to the next slide',r.get('code')==400 and st()['shown']==4,(r,left(4)))
    n=st()['undo']['n']; g.evaluate("resetTimer?.(4); 1") if False else None
    do(action='time',id=3,by=300); do(action='time',id=3,by=-60); do(action='undo',step=str(st()['undo']['n'])); ok('count up',near(T1(3)['e'],300,.1),T1(3)['e']); n=str(st()['undo']['n']); do(action='undo',step=n); e=T1(3)['e']; m=st()['undo']; do(action='undo',step=n); ok('the same tap twice takes back one thing',T1(3)['e']==e==0 and st()['undo']==m,(e,T1(3)))
    ok('another phone has its own',st(key2)['undo'] is None and post('remote/do',{'key':key2,'action':'undo','step':'1'}).get('code')==400)
    # slides
    h.click('#tabs [data-tab=edit]'); n=len(timers()); h.click('.add'); h.fill('#k-time','500'); h.fill('#k-name','Oops'); h.click('#sheet-yes'); z(.7); ok('added',len(timers())==n+1); undo(); ok('Undo takes it away, on the Mac too',len(timers())==n and 'Oops' not in h.inner_text('#edit') and not g.evaluate("timers.some(t=>t.name=='Oops')")); 
    post('remote/save',{'key':key,'name':'Live one','type':'countdown','duration_seconds':60}); i=max(timers()); do(action='show',id=i); z(.6); h.click('#undo'); z(.6); ok('on the big screen: not taken away',i in timers() and 'big screen' in h.inner_text('#toast') and not h.is_disabled('#undo'),h.inner_text('#toast')); do(action='show',id=1); z(.6); undo(); ok('after another slide: gone',i not in timers())
    was=timers()[1]; a=left(1); t1=time.time(); post('remote/save',{'key':key,'id':1,'name':'Sermon X','title':'T','duration_seconds':1500}); z(.6); ok('edited while running',left(1)>1497); undo(); t=timers()[1]; ok('Undo: name, title, length and time all back',all(t[k]==was[k] for k in ('name','title','show_title','duration_seconds')) and near(left(1),a-(time.time()-t1)) and T1(1)['r']==1,(t,left(1),a))
    post('remote/save',{'key':key,'id':2,'name':'From phone'}); put(2,{'name':'From Mac'}); z(.5); h.click('#undo'); z(.6); ok('changed on the Mac since: the Mac wins',timers()[2]['name']=='From Mac' and 'changed since' in h.inner_text('#toast'),h.inner_text('#toast'))
    h.set_viewport_size({'width':320,'height':568}); z(.3); h.screenshot(path=T+'/un3.png'); ok('fits a small phone',h.evaluate('document.documentElement.scrollWidth-innerWidth')<=0); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
