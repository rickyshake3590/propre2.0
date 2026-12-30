import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/en'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3330/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
json.dump({'timers':[{'id':1,'name':'A','duration_seconds':600,'type':'countdown','service_id':1}],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3330','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1440,'height':1300}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(3000); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); time.sleep(1); al=lambda:json.load(urllib.request.urlopen(U+'api/timers')); at=lambda:g.evaluate("document.activeElement.id||document.activeElement.tagName")
    g.locator('.template',has_text='3MOF').first.click()
    g.click('#f-duration'); g.fill('#f-duration','05:00'); g.keyboard.press('Enter'); time.sleep(.3); ok('create: Enter leaves the box, nothing made',len(al())==1 and at()=='BODY' and g.input_value('#f-duration')=='05:00',(len(al()),at())); ok('preview has it','5:00' in g.inner_text('#form-preview')); g.keyboard.press('Enter'); time.sleep(.3); ok('Enter again: nothing',len(al())==1)
    g.click('#f-name'); g.keyboard.press('Enter'); g.click('.template >> nth=5'); g.click('#s-duration'); g.keyboard.press('Enter'); time.sleep(.3); ok('name and small timer too',len(al())==1)
    g.click('#create-form button[type=submit]'); time.sleep(.6); ok('the button makes it',len(al())==3,len(al()))
    g.click('#tab-edit'); g.select_option('#edit-pick','1',force=True); time.sleep(.2); g.fill('#e-duration','07:00'); g.keyboard.press('Enter'); time.sleep(.4); ok('edit: Enter only confirms',al()[0]['duration_seconds']==600 and g.input_value('#e-duration')=='07:00' and at()=='BODY'); g.click('#edit-form button[type=submit]'); time.sleep(.5); ok('Save saves',[t for t in al() if t['id']==1][0]['duration_seconds']==420)
    n=g.locator('.preview-card[data-id="1"] .editable-name'); n.dblclick(); time.sleep(.2); g.keyboard.press('Meta+a'); g.keyboard.type('New name'); g.keyboard.press('Enter'); time.sleep(.5); ok('name on the slide: Enter still saves',[t for t in al() if t['id']==1][0]['name']=='New name'); g.click('.control-row[data-id="1"] .row-time'); time.sleep(.2); g.keyboard.press('Meta+a'); g.keyboard.type('09:00'); g.keyboard.press('Enter'); time.sleep(.5); ok('time in Timer Controls: Enter still saves',[t for t in al() if t['id']==1][0]['duration_seconds']==540)
    ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
