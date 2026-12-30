# The numbers of a small timer in a Big + small slide can be changed: in Edit and in Timer Controls
import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/cb'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3278/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
mk=lambda i,n,**k:{'id':i,'name':n,'duration_seconds':2400,'type':'countdown','service_id':1,'size':'large','position':'middle-center',**k}
json.dump({'timers':[mk(1,'Combo down',inset_id=2,inset_size='medium',show_current_time=1),mk(2,'Down small',duration_seconds=300,colour='yellow'),mk(3,'Combo up',inset_id=4,inset_size='medium',show_current_time=1),mk(4,'Up small',type='countup',duration_seconds=0,colour='red'),mk(5,'Plain')],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3278','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
srv=lambda i:[t for t in json.load(urllib.request.urlopen(U+'api/timers')) if t['id']==i][0]['duration_seconds']
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1440,'height':1000}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(3000); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); g.wait_for_timeout(900)
    wt=g.wait_for_timeout; pick=lambda i:(g.select_option('#edit-pick',str(i)),wt(300)); un=lambda:g.evaluate("unsavedEdits().map(c=>c.key)"); prev=lambda:g.inner_text('#edit-preview .inset-value'); save0=lambda:(g.click('#edit-form button[type=submit]'),wt(400)); val=lambda:g.input_value('#e-small-length')
    def save():
        save0(); g.wait_for_timeout(250); b=g.locator('#modal-actions button:has-text("Start again")')
        if b.is_visible(): b.click(); g.wait_for_timeout(500)
    g.click('#tab-edit'); pick(1); ok('box shows the length of the small timer',g.is_visible('#e-small-length') and val()=='5:00' or val()=='05:00',val()); ok('nothing to save yet',un()==[],un())
    g.fill('#e-small-length',''); g.type('#e-small-length','0730'); wt(200); ok('typed with a colon, preview follows, only that is changed',val()=='07:30' and prev().lstrip('0')=='7:30' and un()==['small'],(val(),prev(),un())); g.screenshot(path=T+'/cb1.png',clip={'x':0,'y':0,'width':900,'height':1000})
    save(); ok('saved; big one kept',srv(2)==450 and srv(1)==2400 and un()==[] and not g.inner_text('#edit-error').strip(),(srv(2),srv(1),un(),g.inner_text('#edit-error'))); ok('slide shows it',g.inner_text('.preview-card[data-id="1"] .inset-value').lstrip('0')=='7:30')
    g.fill('#e-small-length','0'); save(); ok('no length: says so, nothing saved','small timer' in g.inner_text('#edit-error') and srv(2)==450,g.inner_text('#edit-error')); g.click('#edit-revert'); wt(200); ok('Revert brings it back',val().lstrip('0')=='7:30' and un()==[],val())
    g.evaluate("startTimer(2);startTimer(1)"); wt(1200); g.fill('#e-small-length','03:00'); save(); r=g.evaluate("[runtime[2].isRunning,getDisplayValue(timers.find(t=>t.id==2)),runtime[1].isRunning,getDisplayValue(timers.find(t=>t.id==1))]"); ok('running: goes on from the new length, the big one is not touched',srv(2)==180 and r[0] and 177<=r[1]<=180 and r[2] and 2390<r[3]<2400,r)
    g.fill('#e-duration','30:00'); g.fill('#e-small-length','04:00'); save(); ok('both lengths in one Save',(srv(1),srv(2))==(1800,240),(srv(1),srv(2)))
    c=g.locator('.control-row[data-id="2"] .row-time'); c.click(); wt(150); g.keyboard.type('0600'); g.keyboard.press('Enter'); wt(400); ok('click the time in Timer Controls: works, and the box in Edit follows',srv(2)==360 and val().lstrip('0')=='6:00' and un()==[],(srv(2),val(),un()))
    pick(3); ok('small count up has no length box',not g.is_visible('#e-small-length') and un()==[],un()); pick(5); ok('plain slide has none',not g.is_visible('#e-small-length') and un()==[],un())
    sel=g.evaluate("selectedId"); c=g.locator('.control-row[data-id="4"] button:has-text("Jump")'); c.scroll_into_view_if_needed(); c.click(); wt(150); ok('Jump on a small count up: a box to type in',g.evaluate("document.activeElement.id")=='jump-input'); g.keyboard.type('0215'); g.keyboard.press('Enter'); wt(200); ok('it goes to that time, the big screen stays',g.inner_text('.control-row[data-id="4"] .row-time')=='2:15' and g.evaluate("selectedId")==sel,g.inner_text('.control-row[data-id="4"] .row-time'))
    g.evaluate("startTimer(4)"); wt(1300); v=g.evaluate("getDisplayValue(timers.find(t=>t.id==4))"); ok('and counts on from there',136<=v<=137,v); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
