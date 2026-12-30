import sys,subprocess,os,shutil,time,json,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/le'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); f=0; U='http://127.0.0.1:3199/'
base={'title':'','show_title':0,'service_id':1,'size':'large','position':'middle-center','colour':'white'}
json.dump({'timers':[{**base,'id':1,'name':'Sermon','duration_seconds':600,'type':'countdown','inset_id':2},{**base,'id':2,'name':'Sermon small','duration_seconds':300,'type':'countdown','size':'small','position':'bottom-right'},{**base,'id':3,'name':'Three','duration_seconds':600,'type':'countdown'}],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3199','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def post(x,b={}): return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+x,data=json.dumps(b).encode(),headers={'Content-Type':'application/json'})))
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); o=b.new_page(viewport={'width':960,'height':540}); o.goto(U+'output.html'); g=b.new_page(viewport={'width':1400,'height':860}); er=[]; g.on('pageerror',lambda e:er.append(str(e))); o.on('pageerror',lambda e:er.append(str(e))); g.goto(U); wt=g.wait_for_timeout; wt(900)
    o.evaluate("window.L=[];(function t(){L.push([layers.length,layers.map(x=>x.el.querySelector('.scene-value')?.textContent||''),!!document.querySelector('.scene-clock')]);requestAnimationFrame(t)})()")
    E=lambda i=1:g.evaluate(f'getElapsed({i})'); srv=lambda:json.load(urllib.request.urlopen(U+'api/live')); clear=lambda:o.evaluate('L.length=0'); faded=lambda:o.evaluate('L.some(x=>x[0]>1)&&L[L.length-1][0]===1'); modal=lambda:g.is_visible('#app-modal'); press=lambda t:g.click(f'#modal-actions button:has-text("{t}")')
    save=lambda:g.evaluate("document.getElementById('edit-form').requestSubmit?document.getElementById('edit-form').requestSubmit():saveEdit(new Event('submit'))")
    g.evaluate("selectTimer(1);startTimer(1);startTimer(2);showTab('edit')"); wt(300); g.evaluate("editTarget=1;renderEditor(true);runtime[1].elapsedBase=60;runtime[2].elapsedBase=60"); wt(1200)
    def setlen(v): g.fill('#e-duration',v); wt(150)
    # a clock
    clear(); a=E(); g.evaluate("document.getElementById('e-clock')?.click()") if g.locator('#e-clock').count() else g.locator('#edit-form label.switch:has-text("clock") input').first.click(); wt(200); t0=time.time(); save(); wt(1300); ok('add a clock: no question, it runs on',not modal() and abs(E()-a-1.5)<.5 and srv()['isRunning'],(a,E())); ok('and it fades in on the big screen',faded() and o.evaluate('L[L.length-1][2]'),o.evaluate('L.map(x=>x[0]).join("")')[:80])
    # length: keep
    setlen('15:00'); note=g.inner_text('#draft-note'); clear(); a=E(); save(); wt(250); txt=g.inner_text('#app-modal'); ok('new length while running: asks',modal() and '"Sermon" is running' in txt and 'Start again from 15:00' in txt and 'Keep going (13:' in txt,txt); g.screenshot(path=T+'/le1.png'); ok('nothing is saved yet',g.evaluate('timers[0].duration_seconds')==600); press('Cancel'); wt(200); ok('Cancel: nothing changed, still typed',g.evaluate('timers[0].duration_seconds')==600 and g.input_value('#e-duration')=='15:00')
    clear(); save(); wt(200); press('Keep going'); wt(1300); ok('Keep going: the time that passed stays',g.evaluate('timers[0].duration_seconds')==900 and 62<E()<75 and srv()['isRunning'],E()); ok('the number fades over',faded()); v=o.evaluate("L.flatMap(x=>x[1]).filter((v,i,a)=>a.indexOf(v)===i)"); ok('big screen: from about 8:5x to 13:5x',any(x.startswith('8:') for x in v) and any(x.startswith('13:') for x in v),v)
    # length: again
    setlen('20:00'); clear(); save(); wt(200); press('Start again'); wt(1300); ok('Start again: from 20:00, still running',E()<3 and srv()['isRunning'] and srv()['timer']['duration_seconds']==1200,E()); v=o.evaluate("L.flatMap(x=>x[1]).filter((v,i,a)=>a.indexOf(v)===i)"); print('   seen',v); ok('faded too',faded())
    # too short
    g.evaluate('runtime[1].elapsedBase=400'); setlen('05:00'); save(); wt(200); txt=g.inner_text('#app-modal'); ok('shorter than what passed: only start again','Keep going' not in txt and 'already passed' in txt,txt); press('Cancel'); g.evaluate('runtime[1].elapsedBase=20'); wt(100); setlen('20:00')
    # paused keep
    g.evaluate('pauseTimer(1)'); wt(200); a=E(); setlen('18:00'); save(); wt(200); ok('paused: says so','is paused' in g.inner_text('#app-modal')); press('Keep going'); wt(600); ok('stays paused at the same time',abs(E()-a)<.01 and not srv()['isRunning'],(a,E()))
    # small one
    g.evaluate('startTimer(1)'); wt(200); a=E(2); A=E(1); g.fill('#e-small-length','08:00'); wt(150); clear(); save(); wt(250); ok('small timer: asks about that one','"Sermon small" is running' in g.inner_text('#app-modal'),g.inner_text('#app-modal')); press('Keep going'); wt(900); ok('both run on',E(2)>a and E(1)>A and g.evaluate("timers.find(t=>t.id==2).duration_seconds")==480,(a,E(2))); ok('fades',faded())
    # not running
    g.evaluate("editTarget=3;renderEditor(true)"); wt(150); setlen('07:00'); save(); wt(400); ok('a timer that is not on: no question',not modal() and g.evaluate("timers.find(t=>t.id==3).duration_seconds")==420)
    # phone
    x=b.new_context(viewport={'width':390,'height':780},has_touch=True,is_mobile=True); h=x.new_page(); h.on('pageerror',lambda e:er.append('phone '+str(e))); h.goto(U+'remote.html#pair='+post('remote/code')['code']); h.wait_for_timeout(1200)
    def edit(v): h.evaluate("openSheet({edit:1})"); h.wait_for_timeout(200); h.fill('#k-time',v); h.tap('#sheet-yes'); h.wait_for_timeout(300)
    a=srv()['elapsed']; edit('25:00'); h.screenshot(path=T+'/le2.png'); ok('phone asks too',h.is_visible('#when') and 'Start again from 25:00' in h.inner_text('#when'),h.inner_text('#when')); h.tap('#when-no'); h.wait_for_timeout(200); ok('Cancel: back in the form',h.is_visible('#sheet') and srv()['timer']['duration_seconds']==1080); h.tap('#sheet-yes'); h.wait_for_timeout(200); h.tap('#when-keep'); h.wait_for_timeout(700); s=srv(); ok('phone Keep going',s['timer']['duration_seconds']==1500 and a<s['elapsed']<a+5 and s['isRunning'],(a,s['elapsed'],s['timer']['duration_seconds']))
    e1=srv()['elapsed']; h.tap('#undo'); h.wait_for_timeout(700); s=srv(); ok('Undo: old length, the time runs on',s['timer']['duration_seconds']==1080 and s['elapsed']>e1 and s['elapsed']<e1+4,(e1,s['elapsed'],s['timer']['duration_seconds'])); edit('26:00'); h.tap('#when-again'); h.wait_for_timeout(700); s=srv(); ok('phone Start again',s['timer']['duration_seconds']==1560 and s['elapsed']<3 and s['isRunning'],s['elapsed']); wt(400); ok('the Mac agrees',E()<4 and g.evaluate('runtime[1].isRunning')); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
