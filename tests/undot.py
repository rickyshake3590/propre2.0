# Cmd+Z and Shift+Cmd+Z for every kind of change
import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/ud'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3274/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x).replace('\n',' / ')[:400])
mk=lambda i,n,**k:{'id':i,'name':n,'duration_seconds':600,'type':'countdown','service_id':1,'size':'large','position':'middle-center','colour':'white','show_title':0,**k}
json.dump({'timers':[mk(1,'A'),mk(2,'B'),mk(3,'Combo',inset_id=4),mk(4,'Combo small'),mk(5,'D')],'services':[{'id':1,'name':'One'},{'id':2,'name':'Two'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3274','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
def al():
    L=json.load(urllib.request.urlopen(U+'api/timers')); L=[{k:v for k,v in t.items() if k!='updated_at'} for t in L]; return sorted(L,key=lambda t:t['id'])
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1440,'height':1100}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(3000); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); g.wait_for_timeout(1000); wt=g.wait_for_timeout
    see=lambda:g.evaluate("[...document.querySelectorAll('#preview-list .preview-card .editable-name')].map(e=>e.textContent)"); toast=lambda:g.inner_text('#toast') if g.is_visible('#toast') else ''
    state=lambda:(al(),see(),g.evaluate("Services.all().map(s=>s.name)")); z=lambda:(g.keyboard.press('Meta+z'),wt(350)); y=lambda:(g.keyboard.press('Meta+Shift+z'),wt(350)); blur=lambda:g.evaluate("document.activeElement.blur()")
    z(); ok('nothing yet: says so','Nothing to undo' in toast(),toast())
    S=[state()]; names=[]
    def did(n): wt(750); blur(); S.append(state()); names.append(n); ok('did: '+n,S[-1]!=S[-2])
    g.click('#tab-create'); g.fill('#f-name','New'); g.fill('#f-duration','05:00'); g.check('#f-small-on'); g.click('#create-form button[type=submit]'); did('create a combo')
    g.click('#tab-edit'); g.select_option('#edit-pick','1',force=True); wt(200); g.fill('#e-duration','07:00'); g.fill('#e-name','A2'); g.click('#edit-form button[type=submit]'); did('edit')
    g.select_option('#edit-pick','3',force=True); wt(200); g.fill('#e-small-length','02:00'); g.fill('#e-duration','30:00'); g.click('#edit-form button[type=submit]'); did('edit big and small together')
    g.evaluate("moveTimerBy(5,-1)"); did('move'); g.click('.control-row[data-id="3"] .icon-danger'); did('delete the combo')
    g.evaluate("organise(2,{highlight:'teal',group_name:'G'})"); did('colour and group')
    g.evaluate("document.querySelector('.preview-card[data-id=\"2\"]') && (Clip.pick(2),Clip.copy(null),Clip.paste())"); did('paste')
    g.evaluate("Store.services({action:'rename',id:2,name:'Evening'}).then(a=>{Services.set(a.services);renderAll()})"); did('rename a tab')
    for k in range(len(names)-1,-1,-1): z(); ok('undo: '+names[k],state()==S[k] and 'Undone' in toast(),(toast(),see(),S[k][1]))
    print('  last message:',toast()); z(); ok('then nothing more','Nothing to undo' in toast())
    for k in range(len(names)): y(); ok('redo: '+names[k],state()==S[k+1] and 'Redone' in toast(),(toast(),see(),S[k+1][1]))
    y(); ok('nothing more to redo','Nothing to redo' in toast())
    z(); z(); g.evaluate("moveTimerBy(5,1)"); wt(750); y(); ok('a new change: redo is over','Nothing to redo' in toast(),toast()); z(); 
    # quick: right after the change
    s0=state(); g.evaluate("moveTimerBy(1,1)"); z(); ok('at once after a change',state()==s0,(see(),s0[1]))
    # running and on the big screen
    g.evaluate("selectTimer(5);startTimer(5)"); wt(1500); g.evaluate("void Clip.remove([5])"); wt(250); g.locator('#modal-actions .btn-danger').click(); wt(900); ok('deleted while live',not g.evaluate("!!getShownTimer()")); z(); e=g.evaluate("[getShownTimer()&&getShownTimer().id,runtime[5]&&runtime[5].isRunning,getElapsed(5)]"); ok('undo: live again and still running',e[0]==5 and e[1] and 2.3<e[2]<4.5,e)
    g.evaluate("startTimer(1)"); wt(500); a=g.evaluate("getElapsed(1)"); g.evaluate("moveTimerBy(1,1)"); wt(700); z(); ok('undo does not touch running timers',g.evaluate("runtime[1].isRunning&&getElapsed(1)")>a)
    n=g.evaluate("createTimer({name:'Tmp',duration_seconds:60,type:'countdown',position:'middle-center',size:'large',colour:'white'}).then(t=>{timers.push(t);runtime[t.id]={isRunning:false,isPaused:false,elapsedBase:0,startedAt:0};saveOrder();renderAll();return t.id})"); wt(750); g.evaluate(f"selectTimer({n})"); wt(300); z(); m=g.inner_text('#app-modal'); ok('would take away the live slide: asks first','big screen' in m,m); g.locator('#modal-actions .btn').first.click(); wt(300); ok('Cancel keeps it',g.evaluate(f"getShownTimer().id=={n}")); z(); g.locator('#modal-actions .btn-danger').click(); wt(400); ok('Undo takes it away',not [t for t in al() if t['id']==n])
    # the button, and text
    g.evaluate("void Clip.remove([2])"); wt(600); k=len(al()); g.click('#toast button'); wt(400); ok('Undo button',len(al())==k+1); 
    s0=state(); g.click('#tab-create'); g.click('#f-name'); g.keyboard.type('abc'); g.keyboard.press('Meta+z'); wt(300); ok('while typing: slides stay',state()==s0)
    g.evaluate("document.getElementById('f-name').value=''"); blur(); g.reload(); wt(900); ok('same after opening again',state()==s0,(see(),s0[1])); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
