import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/cs'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3320/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
mk=lambda i,n,t='countdown',**k:{'id':i,'name':n,'duration_seconds':0 if t=='countup' else 600,'type':t,'service_id':1,'size':'large','position':'middle-center','colour':'white','show_title':0,**k}
json.dump({'timers':[mk(1,'Down'),mk(2,'Up','countup'),mk(3,'Altar','altar-call'),mk(4,'Other')],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3320','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
def call(path,body): return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+path,data=json.dumps(body).encode(),headers={'Content-Type':'application/json'})))
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1440,'height':1300}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(3000); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); time.sleep(1)
    run=lambda i:g.evaluate('i=>!!runtime[i].isRunning',i); card=lambda i:(g.locator(f'.preview-card[data-id="{i}"] .scene').click(),time.sleep(.35)); tm=lambda n:[t for t in json.load(urllib.request.urlopen(U+'api/timers')) if t['name']==n][0]
    def edit(i,on,**k):
        g.click('#tab-edit'); g.select_option('#edit-pick',str(i),force=True); time.sleep(.2); was=g.is_checked('#e-click-start'); g.set_checked('#e-click-start',on); g.click('#edit-form button[type=submit]'); time.sleep(.5); return was
    card(1); ok('countdown waits, as before',not run(1)); card(2); ok('count up starts, as before',run(2)); card(3); ok('altar call starts, as before',run(3)); g.evaluate('stopTimer&&0'); card(4)
    ok('edit shows off for countdown',edit(1,True)==False); ok('saved',tm('Down')['click_start']==1); ok('saving starts nothing',not run(1)); card(1); ok('now a click starts it',run(1)); g.screenshot(path=T+'/c1.png',full_page=True)
    e=g.evaluate('getElapsed(1)'); card(4); card(1); ok('click again: runs on',run(1) and g.evaluate('getElapsed(1)')>e); g.evaluate('pauseTimer(1)'); time.sleep(.2); e=g.evaluate('getElapsed(1)'); card(4); card(1); ok('paused: resumes',run(1) and abs(g.evaluate('getElapsed(1)')-e)<.8)
    g.evaluate('pauseTimer(3);stopTimer(3)'); time.sleep(.3); ok('edit shows on for altar',edit(3,False)==True); card(4); card(3); ok('altar waits now',not run(3)); g.evaluate('startTimer(3)'); ok('start still works',run(3))
    g.keyboard.press('Meta+z'); time.sleep(.6); ok('undo',tm('Altar')['click_start']==1); 
    # the switch in the right-click menu
    def menu(i): g.locator(f'.preview-card[data-id="{i}"] .scene').click(button='right'); time.sleep(.2)
    sw=lambda:g.get_attribute('#ctx-click','aria-checked'); C=lambda i:g.evaluate('i=>timers.find(t=>t.id===i).click_start',i); live=g.evaluate('getShownTimer().id'); was=run(4)
    menu(4); ok('menu says off',sw()=='false'); g.click('#ctx-click'); time.sleep(.1); g.screenshot(path=T+'/c3.png'); ok('it turns',sw()=='true'); time.sleep(.8); ok('saved, and the menu is closed',C(4)==1 and tm('Other')['click_start']==1 and not g.is_visible('#ctx-menu')); ok('starts and shows nothing by itself',run(4)==was and g.evaluate('getShownTimer().id')==live)
    g.keyboard.press('Meta+z'); time.sleep(.7); ok('undo in one step',C(4)==0); menu(3); ok('menu says on',sw()=='true'); r3=run(3); e=g.evaluate('getElapsed(3)'); g.click('#ctx-click'); time.sleep(.8); ok('turned off: a running timer goes on',C(3)==0 and run(3)==r3 and g.evaluate('getElapsed(3)')>=e)
    g.evaluate('Clip.pick(2),Clip.pick(3),Clip.pick(4)'); menu(3); g.click('#ctx-click'); time.sleep(1); ok('several slides at once',[C(i) for i in (2,3,4)]==[1,1,1]); g.keyboard.press('Meta+z'); time.sleep(.7); ok('all back in one step',[C(i) for i in (2,3,4)]==[1,0,0],[C(i) for i in (2,3,4)]); g.evaluate('organise(3,{click_start:true})'); g.keyboard.press('Escape'); time.sleep(.6)
    # the clock, the same way
    menu(3); ok('clock: off',g.get_attribute('#ctx-clock','aria-checked')=='false'); e=g.evaluate('getElapsed(3)'); g.click('#ctx-clock'); time.sleep(.9); ok('clock on, saved, menu closed',tm('Altar')['show_current_time']==1 and not g.is_visible('#ctx-menu') and g.locator('.preview-card[data-id="3"] .scene-clock').count()==1); ok('the timer did not notice',g.evaluate('getElapsed(3)')>=e and run(3)==r3); g.keyboard.press('Meta+z'); time.sleep(.7); ok('undo',tm('Altar')['show_current_time']==0)
    # the sub-menus
    menu(4); n=g.locator('#ctx-menu > .ctx-item:visible').count(); ok('a short menu: at most 7 lines',n<=7,n); ok('sub-menus are closed',not g.is_visible('#ctx-more-list') and not g.is_visible('#ctx-move-list')); g.hover('#ctx-more'); time.sleep(.35); ok('More opens with the mouse on it',g.is_visible('#ctx-duplicate') and g.is_visible('#ctx-key')); ok('Paste is faded with nothing to paste',g.get_attribute('#ctx-paste','aria-disabled')=='true'); g.screenshot(path=T+'/c4.png'); g.click('#ctx-copy'); time.sleep(.2); menu(4); g.hover('#ctx-more'); time.sleep(.35); ok('then it can',g.get_attribute('#ctx-paste','aria-disabled')=='false'); n=g.evaluate('timers.length'); g.click('#ctx-paste'); time.sleep(.7); ok('pastes',g.evaluate('timers.length')==n+1); g.keyboard.press('Meta+z'); time.sleep(.7); ok('undo the paste',g.evaluate('timers.length')==n); g.keyboard.press('Escape')
    menu(4); g.click('#ctx-move'); time.sleep(.2); ok('Move to: opens with a click too, More is closed',g.is_visible('#ctx-new-group') and not g.is_visible('#ctx-more-list')); g.fill('#ctx-new-group input','Late'); g.keyboard.press('Enter'); time.sleep(.6); ok('into a new group',tm('Other')['group_name']=='Late' and not g.is_visible('#ctx-menu')); menu(4); g.hover('#ctx-move'); time.sleep(.35); g.click('#ctx-groups [data-group=""]'); time.sleep(.6); ok('and out',not tm('Other')['group_name'])
    # the mark in the name bar says what a click will do
    mark=lambda i:g.locator(f'.preview-card[data-id="{i}"] .click-mark').is_visible(); dot=lambda i:g.locator(f'.preview-card[data-id="{i}"] .run-dot').is_visible()
    g.evaluate("(async()=>{[1,2,3,4].forEach(i=>{pauseTimer(i);stopTimer(i)});await organise(4,{click_start:false});await organise(2,{click_start:true})})()"); time.sleep(.8); st=lambda:[(mark(i),dot(i)) for i in (1,2,3,4)]; ok('mark on the ones that start, no dots',st()==[(True,False),(True,False),(True,False),(False,False)],st()); g.screenshot(path=T+'/c5.png')
    same=[]
    for i in (1,2,3,4): m=mark(i); card(i); same.append(m==run(i))
    ok('a click does what the mark says',all(same),same); ok('running: the dot, not the mark',st()==[(False,True)]*3+[(False,False)],st()); g.evaluate('pauseTimer(2);pauseTimer(3)'); time.sleep(.3); ok('paused: a countdown goes on with a click, a count up does not',(mark(3),mark(2))==(True,False),(mark(3),mark(2))); card(4); card(2); card(3); ok('and so it is',run(3) and not run(2))
    # type change gives the usual
    g.select_option('#edit-pick','4',force=True); time.sleep(.2); g.select_option('#e-type','countup',force=True); g.evaluate("document.getElementById('e-type').dispatchEvent(new Event('change',{bubbles:true}))"); ok('type change: usual for the type',g.is_checked('#e-click-start')); g.click('#edit-revert') if g.locator('#edit-revert').is_enabled() else None
    # create + templates
    g.click('#tab-create')
    for n,want in(('Sermon',False),('ALTAR CALL',True),('Count up',True),('3MOF',False)):
        g.locator('.template',has_text=n).first.click(); ok('template '+n,g.is_checked('#f-click-start')==want)
    g.locator('.template',has_text='Sermon').first.click(); g.check('#f-click-start'); g.fill('#f-name','Quick'); g.click('#create-form button[type=submit]'); time.sleep(.6); q=tm('Quick'); ok('created with it',q['click_start']==1); ok('form is off again',not g.is_checked('#f-click-start')); card(4); card(q['id']); ok('and starts',run(q['id']))
    g.click('#template-edit'); time.sleep(.3); g.locator('.tm-row',has_text='Sermon').first.locator('[data-do=edit]').click(); time.sleep(.2); ok('template form: off',not g.is_checked('#tm-click')); g.check('#tm-click'); g.screenshot(path=T+'/c2.png'); g.click('#tm-save'); time.sleep(.2); g.keyboard.press('Escape'); time.sleep(.2); g.locator('.template',has_text='Sermon').first.click(); ok('changed template',g.is_checked('#f-click-start'))
    # copy and file
    g.evaluate(f"Clip.pick({q['id']}),Clip.copy(null),void Clip.paste()"); time.sleep(.6); ok('copy keeps it',tm('Quick (copy)')['click_start']==1)
    # phone
    code=call('remote/code',{}).get('code'); key=call('remote/pair',{'code':code,'name':'P'})['key']; g.evaluate('stopTimer(1)'); g.evaluate('pauseTimer(1);stopTimer(1)'); time.sleep(.4); g.evaluate('selectTimer(4)'); time.sleep(.4); call('remote/do',{'key':key,'action':'show','id':'1'}); time.sleep(.4); ok('phone starts it too',run(1)); 
    g.reload(); time.sleep(.8); ok('kept',g.evaluate('timers.find(t=>t.id===1).click_start')==1); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
