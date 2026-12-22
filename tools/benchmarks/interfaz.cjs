// Desde MNTG. CHROME apunta a Chromium. PLAYWRIGHT_CORE al módulo disponible.
const {chromium}=require(process.env.PLAYWRIGHT_CORE||'playwright-core'),assert=require('node:assert/strict')
const {pathToFileURL}=require('node:url')
;(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME})
 try{
 for(const [width,height] of [[1920,1200],[1366,768],[1280,720],[375,812],[960,600]]){
 const p=await browser.newPage({viewport:{width,height},reducedMotion:'reduce'}),errors=[]
 p.setDefaultTimeout(2200)
 p.on('pageerror',e=>errors.push(e.message));p.on('requestfailed',r=>errors.push(r.url()))
 await p.clock.install()
 await p.goto(pathToFileURL(process.cwd()+'/Estudio.html').href)
 await p.evaluate(()=>document.fonts.ready)
 const click=s=>p.locator(s).click(),shot=async name=>{if(process.env.CAPTURAS&&width===1920)await p.screenshot({path:name+'.png'})}
 assert.deepEqual(errors,[])
 await shot('Fusion')
 await click('#mediaToggle');await shot('Inicio');await click('#mediaToggle')
 await click('#clock');await shot('Clima');await click('#days button:nth-child(2)');assert.equal(await p.innerText('#degrees'),'26°C')
 await click('#returnHome')
 await click('#prefs');await shot('Ajustes')
 await click('[data-name=matcha]');await p.uncheck('#showWeather');await click('#undo')
 assert.equal(await p.isChecked('#showWeather'),true)
 await click('[data-name=bermellon]');await click('#save');await click('#sections button:nth-child(2)')
 await click('#external');await p.selectOption('#zoom',{index:1});await click('#save');await p.clock.fastForward(31000)
 assert.equal(await p.inputValue('#zoom'),'100 %')
 await p.selectOption('#arrange',{index:2});await click('#save');await p.keyboard.press('Escape')
 assert.equal(await p.inputValue('#arrange'),'Extender a la derecha')
 await p.selectOption('#arrange',{index:1});await click('#save');await click('#save')
 await p.fill('#find','rgb');await p.press('#find','Enter');assert(await p.isVisible('#machine'))
 await p.keyboard.press('Escape');assert.equal(await p.inputValue('#find'),'');await p.keyboard.press('Escape');await p.waitForSelector('#settings',{state:'hidden'});assert.equal(await p.evaluate(()=>document.activeElement.id),'prefs')
 await click('#prefs');await click('[data-name=sala]');await click('#save');await click('#exit')
 await click('#toAudio');await click('#mono');await p.selectOption('#routes select:first-of-type >> nth=0',{index:2})
 await click('#tools [data-mode="1"]');await p.clock.fastForward(3000);await shot('Mezclador')
 await p.fill('#query','paleta');await click('#tools [data-mode="2"]');await click('#tools [data-mode="1"]');assert.equal(await p.inputValue('#query'),'paleta')
 await click('#railToggle');await click('#record');await p.keyboard.press('Escape');assert.equal(await p.isVisible('#rail'),false)
 assert.deepEqual(errors,[])
 console.log(width,await p.evaluate(()=>[document.body.scrollWidth,document.querySelector('#audio').scrollHeight,document.querySelector('#audio').clientHeight]))
 await p.close()
 }
 }finally{await browser.close()}
})()
