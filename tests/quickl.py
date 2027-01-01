# The small box for a new length: Command and two clicks on a slide, or the right-click menu
import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/ql'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3506/'; z=time.sleep
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400],flush=True)
S=lambda i,n,t='countdown',**k:{'id':i,'name':n,'title':'','show_title':0,'duration_seconds':0 if t in('countup','text') else 600,'type':t,'service_id':1,**k}
json.dump({'timers':[S(1,'Live'),S(2,'Sermon <b>x</b>',inset_id=6,click_start=1),S(3,'Up','countup'),S(4,'Notice','text',text='Hello'),S(5,'Altar','altar-call'),S(6,'Small',duration_seconds=300)],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3506','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL); z(.8)
L=lambda i:next(t for t in json.load(urllib.request.urlopen(U+'api/timers')) if t['id']==i)['duration_seconds']
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1440,'height':900}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(3000); g.goto(U); z(1)
    K=g.keyboard; E=g.evaluate; seen=lambda:g.is_visible('#quick-length'); shown=lambda:E('getShownTimer()?.id'); run=lambda i:E('i=>!!runtime[i].isRunning',i); el=lambda i:E('i=>getElapsed(i)',i); picked=lambda:E("document.querySelectorAll('.preview-card.is-picked').length")
    def cc(i,part='.scene',gap=.08): K.down('Meta'); c=g.locator(f'.preview-card[data-id="{i}"] {part}'); c.click(); z(gap); c.click(); K.up('Meta'); z(.2)
    def menu(i,sel='.preview-card'): g.locator(f'{sel}[data-id="{i}"]').first.click(button='right'); z(.2)
    def typed(v,key='Enter'): K.type(v); (K.press(key) if key else None); z(.6)
    g.locator('.preview-card[data-id="1"] .scene').click(); z(.4); E('startTimer(1)'); z(.3)
    cc(2); ok('opens with its length, ready to type',seen() and g.input_value('#ql-time')=='10:00' and E("document.activeElement.id")=='ql-time'); ok('its name is only text',g.inner_text('#ql-name')=='Sermon <b>x</b>'); ok('big screen stays, nothing starts, nothing picked',shown()==1 and not run(2) and picked()==0,(shown(),run(2),picked())); g.screenshot(path=T+'/ql1.png')
    a=g.locator('#quick-length').bounding_box(); c=g.locator('.preview-card[data-id="2"]').bounding_box(); ok('it is at the slide',abs(a['x']+a['width']/2-c['x']-c['width']/2)<60 and a['y']<c['y']+c['height'] and a['y']+a['height']>c['y'],(a,c))
    typed('1230',None); ok('typing gives 12:30',g.input_value('#ql-time')=='12:30'); K.press('Enter'); z(.6); ok('Enter saves',L(2)==750 and not seen() and shown()==1 and not run(2)); ok('on the slide',"12:30" in g.inner_text('.preview-card[data-id="2"]')); K.press('Meta+z'); z(.8); ok('undo',L(2)==600,L(2))
    cc(2); typed('500','Escape'); ok('Escape leaves it',L(2)==600 and not seen()); cc(2); K.type('500'); g.click('#ql-row button'); z(.6); ok('Set saves',L(2)==300); cc(2); K.type('900'); g.mouse.click(700,880); z(.4); ok('a click beside it leaves it',L(2)==300 and not seen())
    cc(2); typed('0'); ok('0 is refused, and says why',seen() and g.is_visible('#ql-error') and L(2)==300); K.press('Space'); ok('Space does not reach the live timer',run(1)); K.press('Escape'); cc(2); K.press('Enter'); z(.4); ok('the same length: nothing',L(2)==300 and not seen())
    cc(2,'.preview-footer'); ok('on the name too',seen() and not g.locator('.name-input').count()); K.press('Escape'); cc(2,gap=.7); ok('two slow clicks are only picks',not seen() and picked()==0); cc(3); ok('count up: says why not',not seen() and 'no length' in g.inner_text('#toast')); cc(4); ok('message: says why not',not seen() and 'no length' in g.inner_text('#toast')); ok('nothing picked',picked()==0)
    K.down('Meta'); g.locator('.preview-card[data-id="5"] .scene').click(); K.up('Meta'); z(.2); ok('one Command click still picks',picked()==1); cc(2); ok('the others stay picked',picked()==1 and seen()); K.press('Escape'); menu(5); ok('menu: one picked slide has it',g.is_visible('#ctx-length')); K.press('Escape'); E('Clip.clear(),Clip.pick(5),Clip.pick(2)'); menu(5); ok('several picked: not in the menu',not g.is_visible('#ctx-length')); K.press('Escape'); E('Clip.clear()')
    # running
    e=el(1); cc(1); ok('running: nothing stops',run(1) and seen()); typed('2000'); ok('asks',g.is_visible('#app-modal') and 'running' in g.inner_text('#app-modal')); g.locator('#modal-actions button',has_text='Cancel').click(); z(.4); ok('Cancel: as it was',L(1)==600 and run(1)); cc(1); typed('2000'); g.locator('#modal-actions button',has_text='Keep going').click(); z(.7); ok('Keep going',L(1)==1200 and run(1) and el(1)>e,el(1)); cc(1); typed('100'); g.locator('#modal-actions button',has_text='Start again').click(); z(.7); ok('Start again',L(1)==60 and run(1) and el(1)<1.5,el(1))
    # menu
    menu(2); ok('menu shows the length now',g.inner_text('#ctx-length .ctx-now')=='5:00'); g.screenshot(path=T+'/ql2.png'); g.click('#ctx-length'); z(.2); ok('menu opens the box',seen() and not g.is_visible('#ctx-menu')); typed('700'); ok('saved',L(2)==420); menu(3); ok('count up: not in the menu',not g.is_visible('#ctx-length')); K.press('Escape'); menu(4); ok('message: not in the menu',not g.is_visible('#ctx-length')); K.press('Escape')
    menu(6,'.control-row'); ok('small timer: in the menu',g.is_visible('#ctx-length')); g.click('#ctx-length'); z(.2); typed('245'); ok('small timer saved',L(6)==165)
    # Edit is open with something that is not saved
    E('editSlide(5)'); z(.3); ok('Edit has the old one',g.input_value('#e-duration') in('10:00','')); cc(5); typed('800'); ok('Edit follows',L(5)==480 and g.input_value('#e-duration') in('08:00','8:00'),g.input_value('#e-duration')); g.fill('#e-name','Half typed'); cc(5); typed('900'); ok('unsaved typing in Edit stays',g.input_value('#e-name')=='Half typed' and L(5)==540); g.click('#edit-form button[type=submit]'); z(.7); ok('and saving it keeps the new length',L(5)==540,L(5))
    g.locator('.preview-card[data-id="2"] .scene').dblclick(); z(.5); ok('two clicks without Command: as before',shown()==2 and not seen() and E('editorId')==2); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
