# The phone: the mark for slides that start with a tap, and the two switches in its form
import sys,time,json,subprocess,os,shutil,urllib.request,urllib.error
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/phsw'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3502/'; z=time.sleep
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400],flush=True)
S=lambda i,n,t='countdown',**k:{'id':i,'name':n,'title':'','show_title':0,'duration_seconds':0 if t in('countup','text') else 600,'type':t,'service_id':1,**k}
json.dump({'timers':[S(1,'Down',click_start=0,inset_id=6),S(2,'Up','countup'),S(3,'Altar','altar-call',highlight='teal'),S(4,'Starts',click_start=1,then_id=5),S(5,'Notice','text',text='Hello'),S(6,'Small',click_start=1)],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3502','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL); z(.8)
def post(x,b={}):
    try: return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+x,data=json.dumps(b).encode(),headers={'Content-Type':'application/json'})))
    except urllib.error.HTTPError as e: return {'code':e.code,**json.load(e)}
timers=lambda:{t['id']:t for t in json.load(urllib.request.urlopen(U+'api/timers'))}
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1380,'height':860}); g.goto(U); z(.6); code=post('remote/code')['code']
    h=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,has_touch=True,is_mobile=True).new_page(); h.set_default_timeout(3000)
    for x in(g,h): x.on('pageerror',lambda e:er.append(str(e)))
    h.goto(U+'remote.html#pair='+code); z(1.2); key=h.evaluate('key'); fd=lambda i:next(t for t in post('remote/state',{'key':key})['slides'] if t['id']==i)
    mark=lambda i:h.locator(f'.slide[data-id="{i}"] .mark').is_visible(); macmark=lambda i:g.locator(f'.preview-card[data-id="{i}"] .click-mark').is_visible(); tap=lambda i:(h.tap(f'.slide[data-id="{i}"] .show'),z(1)); row=lambda n:(h.locator('.list button',has_text=n).first.click(),z(.3)); tab=lambda n:(h.click(f'#tabs [data-tab={n}]'),z(.3))
    ok('mark on the ones that start',[mark(i) for i in(1,2,3,4)]==[False,True,True,True],[mark(i) for i in(1,2,3,4)]); ok('same as on the Mac',all(mark(i)==macmark(i) for i in(1,2,3,4))); h.screenshot(path=T+'/ps1.png')
    same=[]
    for i in(1,2,3,4,5): m=mark(i) if i<5 else False; tap(i); same.append(m==bool(fd(i)['r']))
    ok('a tap does what the mark says',all(same),same); ok('running: no mark',not any(mark(i) for i in(1,2,3,4))); post('remote/do',{'key':key,'action':'pause','id':2}); post('remote/do',{'key':key,'action':'pause','id':4}); z(.8); ok('paused: a countdown goes on with a tap, a count up waits',mark(4) and not mark(2)); ok('Mac agrees',all(mark(i)==macmark(i) for i in(1,2,3,4))); e=fd(4)['e']; tap(4); ok('and it goes on from there',fd(4)['r']==1 and fd(4)['e']>=e)
    # Edit
    tab('edit'); row('Down'); ok('switches as they are',h.is_visible('#k-switches') and not h.is_checked('#k-click') and h.is_checked('#k-clock')==bool(timers()[1]['show_current_time'])); was=timers()[1]; clk=bool(was['show_current_time'])
    h.locator('#k-switches label').nth(0).tap(); h.screenshot(path=T+'/ps2.png'); h.click('#sheet-yes'); z(.8); t=timers()[1]; ok('only that is changed',t['click_start']==1 and {k:v for k,v in t.items() if k not in('click_start','updated_at')}=={k:v for k,v in was.items() if k not in('click_start','updated_at')},t); ok('it starts nothing',fd(1)['r']==0); tab('slides'); ok('mark is there',mark(1) and macmark(1))
    h.click('#undo'); z(.8); ok('undo on the phone',timers()[1]['click_start']==0 and not mark(1)); e=fd(4)['e']; tab('edit'); row('Starts'); h.locator('#k-switches label').nth(1).tap(); h.click('#sheet-yes'); z(.8); ok('clock on a running timer: it goes on',timers()[4]['show_current_time']==(0 if fd(4)['clock']==0 else 1) and fd(4)['r']==1 and fd(4)['e']>e); live=json.load(urllib.request.urlopen(U+'api/live')); ok('the big screen follows',live['timer']['id']==4 and live['timer']['show_current_time']==timers()[4]['show_current_time'],json.dumps(live)[:300])
    row('Notice'); ok('message: no switches',not h.is_visible('#k-switches')); h.click('#sheet-no'); row('Small'); ok('small timer: no switches',not h.is_visible('#k-switches')); h.click('#sheet-no'); row('Up'); h.click('#sheet-yes'); z(.3); ok('nothing changed: nothing sent',not h.is_visible('#sheet'))
    # New
    def new(kind,name,n=None):
        h.click('.add'); h.click(f'[data-kind={kind}]'); d0=(h.is_checked('#k-click'),h.is_checked('#k-clock'))
        if n is not None: h.locator('#k-switches label').nth(n).tap()
        if kind!='countup': h.fill('#k-time',''); h.type('#k-time','500')
        h.fill('#k-name',name); h.click('#sheet-yes'); z(.8); t=max(timers().values(),key=lambda t:t['id']); return d0,(t['name'],t['click_start'],t['show_current_time'])
    ok('new: usual for its kind',new('countdown','A')==((False,True),('A',0,1)) and new('countup','B')==((True,True),('B',1,1)) and new('altar-call','C')==((True,True),('C',1,1))); ok('new: changed',new('countdown','D',0)[1]==('D',1,1) and new('countup','E',1)[1]==('E',1,0))
    # An older page still works, and wrong values cannot do harm
    post('remote/save',{'key':key,'once':'oldpage1','name':'Old','type':'countup','title':'','text':'','duration_seconds':0,'service':1}); t=max(timers().values(),key=lambda t:t['id']); ok('a page from before: as it was',(t['name'],t['click_start'],t['show_current_time'])==('Old',1,1),t)
    ok('refused for a message and a small timer',all(post('remote/save',{'key':key,'id':i,'click_start':1}).get('code')==400 for i in(5,6))); ok('odd values',post('remote/save',{'key':key,'id':1,'click_start':{'x':1}}).get('code')==400 and post('remote/save',{'id':1,'click_start':1}).get('code')==401); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
