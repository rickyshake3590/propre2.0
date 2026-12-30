import sys,time; sys.path.insert(0,sys.argv[2])
from pair import *; from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
P=Pair(R,T+'/d7',3430,[mk(i,f'S{i}') for i in range(1,8)],[{'id':1,'name':'S'}],[]); A=P.a; A.call('link/leave',{}); P.b.call('link/leave',{}); time.sleep(.4)
try:
  with sync_playwright() as w:
    c=w.chromium.launch().new_context(viewport={'width':1400,'height':860}); g=c.new_page(); er=[]; g.on('pageerror',lambda e:er.append(str(e))); g.route('**/api/output*',lambda r:r.abort()); u=f'http://127.0.0.1:{A.p}/'; g.goto(u); time.sleep(1.2)
    W=lambda q='.left-panel':round(g.locator(q).bounding_box()['width']); M=g.mouse
    def drag(to):
        b=g.locator('#side-edge').bounding_box(); y=b['y']+200; M.move(b['x']+5,y); M.down(); M.move((b['x']+to)/2,y,steps=5); M.move(to,y,steps=5); M.up(); time.sleep(.2)
    ok('usual',W()==330,W()); g.screenshot(path=T+'/w1.png'); g.locator('.preview-card').nth(2).click(); time.sleep(.3)
    drag(520); ok('follows the mouse',abs(W()-520)<8,W()); g.screenshot(path=T+'/w2.png'); ok('nothing else was clicked',g.evaluate('getShownTimer().name')=='S3'); ok('no text selected',g.evaluate('String(getSelection())')=='')
    fits=lambda:g.evaluate("[...document.querySelectorAll('.left-panel .scene')].filter(e=>e.offsetWidth).every(e=>Math.abs(e.getBoundingClientRect().width-e.parentElement.getBoundingClientRect().width)<4)"); ok('its preview grew too',fits())
    g.keyboard.press('ArrowRight'); time.sleep(.2); ok('arrows still change slides',g.evaluate('getShownTimer().name')=='S4' and abs(W()-520)<8,(g.evaluate('getShownTimer().name'),W()))
    g.reload(); time.sleep(1.2); ok('remembered',abs(W()-520)<8,W()); drag(1390); mx=W(); ok('slides keep room',W('.middle-panel')>=330 and mx<=680,(mx,W('.middle-panel'))); g.screenshot(path=T+'/w3.png'); drag(20); ok('smallest',W()==315,W()); g.screenshot(path=T+'/w4.png')
    drag(600); g.set_viewport_size({'width':1000,'height':700}); time.sleep(.3); ok('smaller window: still room, nothing cut off',W('.middle-panel')>=330 and g.evaluate('document.documentElement.scrollWidth<=innerWidth'),(W(),W('.middle-panel'))); g.screenshot(path=T+'/w5.png'); g.set_viewport_size({'width':1400,'height':860}); time.sleep(.3); ok('comes back',abs(W()-600)<8,W())
    g.click('#side-btn'); time.sleep(.2); ok('hidden: no edge',not g.is_visible('#side-edge')); g.click('#side-btn'); time.sleep(.2); ok('shown: same width',abs(W()-600)<8,W()); b=g.locator('#side-edge').bounding_box(); M.dblclick(b['x']+5,b['y']+200); time.sleep(.2); ok('double-click: usual',W()==330,W()); g.reload(); time.sleep(1); ok('and stays usual',W()==330)
    g.locator('#side-edge').focus(); g.keyboard.press('ArrowRight'); ok('by keyboard',W()==350,W()); ok('no errors',not er and not P.err,(er,P.err))
finally: P.stop()
print('fails',f)
