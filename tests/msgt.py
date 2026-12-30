import sys,time,json,subprocess,os,shutil,urllib.request,io
from PIL import Image
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/mg'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json')
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3098','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8); f=0; U='http://127.0.0.1:3098/'
al=lambda:json.load(urllib.request.urlopen(U+'api/timers')); last=lambda:max(al(),key=lambda t:t['id'])
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
def box(png):
    im=Image.open(io.BytesIO(png)).convert('L').point(lambda v:255 if v>90 else 0); w,h=im.size; b=im.getbbox(); return [round(x,1) for x in(b[0]/w*100,100-b[2]/w*100,b[1]/h*100,100-b[3]/h*100)] if b else None
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1400,'height':1000}); o=b.new_page(viewport={'width':1920,'height':1080}); g.set_default_timeout(4000); [q.on('pageerror',lambda x:er.append(str(x))) for q in(g,o)]; g.goto(U); o.goto(U+'output.html'); time.sleep(.7)
    ok('no extra tab',g.locator('.left-panel .left-tab').count()==2); g.click(".preview-card[data-id='8'] .scene"); time.sleep(.3); g.click('#pane-create h3 >> nth=1'); g.click('#f-title'); ok('using the form keeps the screen',g.locator('#live-content .scene').is_visible())
    g.fill('#f-title','Hello'); g.screenshot(path=T+'/m0.png'); g.click('#f-message-line'); ok('switch on',g.is_visible('#f-text') and not g.is_visible('#f-title') and not g.is_visible('#f-type') and not g.is_visible('#f-layout')); ok('title kept as start',g.input_value('#f-text')=='Hello')
    g.click('#f-message-line'); ok('off puts back',g.input_value('#f-title')=='Hello' and g.is_visible('#f-type') and g.locator('#f-type option').count()==3); g.click('#f-message-line')
    M='Please silence your phones\nThank you'; g.fill('#f-text',''); g.click('#f-text'); g.keyboard.type('Please silence your phones'); g.keyboard.press('Enter'); g.keyboard.type('Thank you'); ok('return makes a new line',g.input_value('#f-text')==M,g.input_value('#f-text')); ok('preview',g.inner_text('#form-preview .scene-value')==M); sw=g.evaluate("(()=>{const r=document.querySelector('#f-message').getBoundingClientRect(),h=document.querySelector('.field-head').getBoundingClientRect();return [r.width,r.height,h.right-r.right]})()"); ok('switch has its full size',sw[0]>=30 and sw[2]>=-.5,sw); g.screenshot(path=T+'/m1.png')
    g.click('#create-form button[type=submit]'); time.sleep(.5); t=last(); ok('saved',(t['type'],t['text'],t['name'],t['title'],t['size'])==('text',M,'Please silence your phones','','large'),t); ok('form is empty again',g.is_visible('#f-title') and g.input_value('#f-text')=='' and not g.is_checked('#f-message'))
    def show(txt,shot=None):
        g.evaluate("async v=>{const x=await updateTimer(%d,{text:v}); const i=timers.findIndex(q=>q.id===x.id); timers[i]=x; selectTimer(x.id)}"%t['id'],txt); time.sleep(.7); return o.screenshot(**({'path':T+shot} if shot else {}))
    for n,txt,s in(('two lines',M,'/m2.png'),('one word','Welcome','/m3.png'),('long','Parents of children in the nursery, please come to the welcome desk after the service. '*2,'/m4.png'),('eight lines','\n'.join('Line %d'%i for i in range(8)),None),('long word','Supercalifragilisticexpialidocious',None)):
        B=box(show(txt,s)); ok('fits and centred: '+n,B and min(B)>=2 and abs(B[0]-B[1])<=1.5 and abs(B[2]-B[3])<=5,B); print('  ',n,B)
    show(M); lines=lambda q,s:q.evaluate("s=>{const e=document.querySelector(s),r=document.createRange();r.selectNodeContents(e);return new Set([...r.getClientRects()].map(x=>Math.round(x.top))).size}",s); a,c=lines(o,'.scene-value'),lines(g,'#live-content .scene-value'); ok('same lines on both',a==c,(a,c)); ok('normal letters',o.evaluate("getComputedStyle(document.querySelector('.scene-value')).fontFamily").startswith('-apple-system') and o.inner_text('.scene-value')==M)
    o.set_viewport_size({'width':1024,'height':768}); time.sleep(.3); B=box(o.screenshot()); ok('refits when the screen changes',min(B)>=2,B); o.set_viewport_size({'width':1920,'height':1080}); g.screenshot(path=T+'/m5.png')
    # edit
    g.click('#tab-edit'); g.select_option('#edit-pick',str(t['id'])); time.sleep(.2); ok('edit opens the message',g.input_value('#e-text')==M and g.is_checked('#e-message') and g.evaluate('unsavedEdits().length')==0); g.fill('#e-text','New\nwords'); time.sleep(.2); g.screenshot(path=T+'/m6.png'); g.click('#edit-form button[type=submit]'); time.sleep(.5); ok('edit saved, name follows',(last()['text'],last()['name'])==('New\nwords','New'),last()); ok('screen follows',(time.sleep(.5),o.inner_text('.scene-value'))[1]=='New\nwords')
    for i in [x['id'] for x in al() if x['type'] not in('blank','text')]:
        g.select_option('#edit-pick',str(i)); time.sleep(.1); g.click('#e-message-line'); on=g.evaluate('unsavedEdits().length'); g.click('#e-message-line'); u=g.evaluate('unsavedEdits()'); ok('on and off again changes nothing: %d'%i,on>0 and not u,(on,u))
    g.select_option('#edit-pick','10'); g.click('#e-message-line'); g.fill('#e-text','Back soon'); g.click('#edit-form button[type=submit]'); time.sleep(.5); x=[q for q in al() if q['id']==10][0]; ok('timer turned into a message',(x['type'],x['text'],x['name'])==('text','Back soon','BF Annc'),x); g.click('#e-message-line'); g.fill('#e-duration','0500'); g.click('#edit-form button[type=submit]'); time.sleep(.5); x=[q for q in al() if q['id']==10][0]; ok('and back into a timer',(x['type'],x['duration_seconds'])==('countdown',300),x); o.reload(); g.reload(); time.sleep(.6); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
