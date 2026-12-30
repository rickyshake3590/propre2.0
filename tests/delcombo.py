# Deleting a Big + small slide takes its small timer along, and Undo brings both back
import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/dc'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3279/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
mk=lambda i,n,**k:{'id':i,'name':n,'duration_seconds':2400,'type':'countdown','service_id':1,'size':'large','position':'middle-center',**k}
json.dump({'timers':[mk(1,'Combo',inset_id=2),mk(2,'Combo small',duration_seconds=300),mk(3,'Plain'),mk(4,'Up',inset_id=5),mk(5,'Up small',type='countup',duration_seconds=0),mk(6,'Other')],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3279','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
al=lambda:sorted(t['id'] for t in json.load(urllib.request.urlopen(U+'api/timers')))
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1440,'height':1000}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(3000); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); g.wait_for_timeout(900); wt=g.wait_for_timeout
    cards=lambda:g.evaluate("[...document.querySelectorAll('#preview-list .preview-card')].map(e=>+e.dataset.id)"); first=cards()
    g.click('.control-row[data-id="1"] .icon-danger'); wt(500); ok('bin on a combo: both gone, no small one left',al()==[3,4,5,6] and cards()==[3,4,6],(al(),cards())); ok('says the slide only','Deleted "Combo".' in g.inner_text('#toast'),g.inner_text('#toast'))
    g.click('#toast button'); wt(500); t=[x for x in json.load(urllib.request.urlopen(U+'api/timers')) if x['id']==1]; ok('Undo: both back, still together, same order',al()==[1,2,3,4,5,6] and t and t[0]['inset_id']==2 and cards()==first,(al(),cards(),first))
    g.click('.control-row[data-id="3"] .icon-danger'); wt(500); ok('a plain slide: only that one',al()==[1,2,4,5,6],al())
    g.evaluate("startTimer(5)"); wt(150); g.evaluate("selectTimer(6)"); wt(400); g.click('.control-row[data-id="4"] .icon-danger'); wt(300); m=g.inner_text('#app-modal'); ok('small one running: asks, with the name of the slide','"Up" is still running' in m,m); g.locator('#modal-actions .btn-danger').click(); wt(500); ok('then both gone',al()==[1,2,6],al())
    g.click('#toast button'); wt(600); ok('Undo: small one runs on',al()==[1,2,4,5,6] and g.evaluate("runtime[5].isRunning&&getElapsed(5)>1"),g.evaluate("JSON.stringify(runtime[5])"))
    g.evaluate("void Clip.remove([1,6])"); wt(300); g.locator("#modal-actions .btn-danger").click(); wt(500); ok('several at once',al()==[4,5],al()); ok('counts slides, not small timers','Deleted 2 slides.' in g.inner_text('#toast'),g.inner_text('#toast')); g.reload(); wt(800); ok('still gone after opening again',cards()==[4],cards()); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
