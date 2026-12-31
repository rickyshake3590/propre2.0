# The phone: "At 0:00" in its form
import sys,time,json,subprocess,os,shutil,urllib.request,urllib.error
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/phz'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3504/'; z=time.sleep
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400],flush=True)
S=lambda i,n,t='countdown',**k:{'id':i,'name':n,'title':'','show_title':0,'duration_seconds':0 if t in('countup','text') else 600,'type':t,'service_id':1,**k}
json.dump({'timers':[S(1,'Down',inset_id=6),S(2,'Up','countup'),S(3,'Altar','altar-call',then_id=2),S(4,'Red',count_over=1),S(5,'Notice','text',text='Hello'),S(6,'Small'),S(7,'Far',service_id=2),S(8,'Crosses',then_id=7),S(9,'<b>Odd</b>')],'services':[{'id':1,'name':'One'},{'id':2,'name':'Two'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3504','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL); z(.8)
def post(x,b={}):
    try: return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+x,data=json.dumps(b).encode(),headers={'Content-Type':'application/json'})))
    except urllib.error.HTTPError as e: return {'code':e.code,**json.load(e)}
timers=lambda:{t['id']:t for t in json.load(urllib.request.urlopen(U+'api/timers'))}
Z=lambda i:(timers()[i]['count_over'],timers()[i]['then_id'])
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1380,'height':860}); g.goto(U); z(.6); code=post('remote/code')['code']
    h=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,has_touch=True,is_mobile=True).new_page(); h.set_default_timeout(3000)
    for x in(g,h): x.on('pageerror',lambda e:er.append(str(e)))
    h.goto(U+'remote.html#pair='+code); z(1.2); key=h.evaluate('key'); st=lambda:post('remote/state',{'key':key}); fd=lambda i:next(t for t in st()['slides'] if t['id']==i)
    row=lambda n:(h.locator('.list button',has=h.locator('b',has_text=n)).first.click(),z(.3)); tab=lambda n:(h.click(f'#tabs [data-tab={n}]'),z(.3)); val=lambda:h.input_value('#k-zero'); opts=lambda:h.locator('#k-zero option').all_inner_texts(); save=lambda:(h.click('#sheet-yes'),z(.8)); no=lambda:(h.click('#sheet-no'),z(.2)); pick=lambda v:h.select_option('#k-zero',v)
    tab('edit'); row('Down'); phone=h.locator('#k-zero option').evaluate_all('o=>o.map(x=>x.value)'); mac=g.evaluate("['','over',...AtZero.choices(timers.find(t=>t.id===1)).map(x=>String(x.id))]"); ok('the same choices as on the Mac',sorted(phone)==sorted(mac) and '7' not in phone and '6' not in phone,(phone,mac)); ok('stay',val()==''); ok('names are only text','Go to <b>Odd</b>' in opts(),opts()); no()
    row('Altar'); ok('shows the slide it goes to',val()=='2'); no(); row('Red'); ok('shows red',val()=='over'); no(); row('Crosses'); ok('one in another service, as it is',val()=='7' and 'Go to Far (Two)' in opts(),opts()); no()
    row('Up'); ok('count up: not there',not h.is_visible('#k-zero')); no(); row('Notice'); ok('message: not there',not h.is_visible('#k-zero')); no(); row('Small'); ok('small timer: stay or red',opts()==['Stay at 0:00','Count up in red'],opts()); pick('over'); save(); ok('small timer saved',Z(6)==(1,None),Z(6))
    was=timers()[1]; row('Down'); pick('3'); h.screenshot(path=T+'/pz1.png'); save(); t=timers()[1]; ok('goes to a slide, nothing else changed',Z(1)==(0,3) and {k:v for k,v in t.items() if k not in('then_id','updated_at')}=={k:v for k,v in was.items() if k not in('then_id','updated_at')},t); ok('the Mac has it',g.evaluate("AtZero.valueFor(timers.find(t=>t.id===1))")=='3'); tab('slides'); ok('the arrow on the slide',h.inner_text('.slide[data-id="1"] .next')=='Altar')
    h.click('#undo'); z(.8); ok('undo',Z(1)==(0,None)); tab('edit'); row('Altar'); pick('over'); save(); ok('slide to red',Z(3)==(1,None)); h.click('#undo'); z(.8); ok('undo gives the slide back',Z(3)==(0,2),Z(3)); row('Red'); pick(''); save(); ok('red to stay',Z(4)==(0,None))
    # new
    h.click('.add'); h.fill('#k-time',''); h.type('#k-time','002'); h.fill('#k-name','Quick'); pick('5'); h.click('[data-kind=countup]'); ok('count up hides it',not h.is_visible('#k-zero')); h.click('[data-kind=countdown]'); ok('and it is kept',val()=='5'); save(); q=max(timers().values(),key=lambda t:t['id']); ok('new slide with it',(q['name'],q['count_over'],q['then_id'],q['duration_seconds'])==('Quick',0,5,2),q)
    # live
    post('remote/do',{'key':key,'action':'show','id':q['id']}); post('remote/do',{'key':key,'action':'start','id':q['id']}); z(2.8); ok('it really goes there at 0:00',st()['shown']==5,st()['shown'])
    post('remote/do',{'key':key,'action':'show','id':1}); post('remote/do',{'key':key,'action':'start','id':1}); z(.6); e=fd(1)['e']; row('Down'); pick('over'); save(); ok('changed while running: it goes on',fd(1)['r']==1 and fd(1)['e']>e and Z(1)==(1,None))
    g.evaluate("runtime[1].elapsedBase=700; renderAll(); 1"); post('remote/do',{'key':key,'action':'time','id':1,'by':-60}); z(.8); L=fd(1); ok('past 0:00, in red',L['e']>L['length'],L); row('Down'); pick('3'); ok('says it comes on at once','as soon as you save' in h.inner_text('#sheet-note'),h.inner_text('#sheet-note')); pick('over'); ok('and not otherwise','as soon as' not in h.inner_text('#sheet-note')); pick('3'); save(); z(.5); ok('and it does',st()['shown']==3,st()['shown'])
    # refused
    bad=[({'id':1,'zero':'1'},'itself'),({'id':1,'zero':'999'},''),({'id':1,'zero':'7'},''),({'id':1,'zero':'6'},''),({'id':6,'zero':'3'},''),({'id':1,'zero':'x'},''),({'id':2,'zero':'over'},''),({'id':5,'zero':'3'},''),({'id':1,'zero':[3]},'')]; b4=timers(); r=[post('remote/save',{'key':key,**q}).get('code') for q,_ in bad]; ok('wrong choices refused, nothing changed',r==[400]*len(bad) and timers()==b4,r); post('remote/save',{'key':key,'once':'oldpage9','name':'Old','type':'countdown','title':'','text':'','duration_seconds':60,'service':1}); q=max(timers().values(),key=lambda t:t['id']); ok('a page from before still adds',(q['name'],q['count_over'],q['then_id'])==('Old',0,None),q)
    ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
