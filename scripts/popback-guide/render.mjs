// npm ci && npm run render on macOS with ffmpeg. No camera, network, or audio track.
import { createCanvas, loadImage, Path2D, GlobalFonts } from '@napi-rs/canvas'
import { writeFileSync } from 'node:fs'
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { fileURLToPath } from 'node:url'

process.chdir(fileURLToPath(new URL('.', import.meta.url)))
const sheet = await loadImage('blaster.webp')
const out = '../../ios/Popback/Resources/tutorial.mp4'
const fps = 30, seconds = 17
const surface = createCanvas(1440,720), c = surface.getContext('2d')
const mint = '#62ffdf', cyan = '#55dffa', white = '#f5fffe', orange = '#ff925c'
const ink = '#06161e', sky = '#102c3c', deep = '#071c29', dim = '#99bfca'
const tau = Math.PI*2, clamp = n => Math.max(0,Math.min(1,n))
const ease = n => clamp(n)**2*(3-2*clamp(n))
const lerp = (a,b,u) => a+(b-a)*u
const font = 'Sukhumvit Set'
if (!GlobalFonts.families.some(f => f.family === font)) throw Error('Install Sukhumvit Set before rendering')

function group(x,y,fn,scale=1,angle=0) {
  c.save(); c.translate(x,y); c.rotate(angle); c.scale(scale,scale); fn(); c.restore()
}
function alpha(value,fn) {
  c.save(); c.globalAlpha *= clamp(value); fn(); c.restore()
}
function shape(fill,stroke,width=1,path) {
  if (fill) { c.fillStyle=fill; path ? c.fill(path) : c.fill() }
  if (stroke) { c.strokeStyle=stroke; c.lineWidth=width; path ? c.stroke(path) : c.stroke() }
}
function box(x,y,w,h,r,fill,stroke,sw) {
  c.beginPath(); c.roundRect(x,y,w,h,r); shape(fill,stroke,sw)
}
function oval(x,y,w,h,fill,stroke,sw) {
  c.beginPath(); c.ellipse(x,y,w,h,0,0,tau); shape(fill,stroke,sw)
}
function disc(x,y,r,fill,stroke,sw) { oval(x,y,r,r,fill,stroke,sw) }
function arc(x,y,r,start,end,col,sw) {
  c.beginPath(); c.arc(x,y,r,start,end); shape(null,col,sw)
}
function draw(path,fill,stroke,sw) { shape(fill,stroke,sw,new Path2D(path)) }
function line(x,y,x2,y2,col,sw=1) {
  c.beginPath(); c.moveTo(x,y); c.lineTo(x2,y2); shape(null,col,sw)
}
function text(s,x,y,size,col=white,face=font,weight=700,align='center') {
  c.textAlign=align; c.fillStyle=col; c.font=weight+' '+size+'px "'+face+'"'
  c.textBaseline='alphabetic'; c.fillText(s,x,y)
}
function gradient(x1,y1,x2,y2,...colors) {
  const g=c.createLinearGradient(x1,y1,x2,y2)
  colors.forEach((col,i)=>g.addColorStop(i/(colors.length-1),col)); return g
}
function glow(x,y,r,col) {
  const g=c.createRadialGradient(x,y,0,x,y,r)
  g.addColorStop(0,col); g.addColorStop(1,col.slice(0,7)+'00'); disc(x,y,r,g)
}
function check(x,y,col,scale=1) {
  group(x,y,()=>draw('M-10 0 L-3 7 L11 -8',null,col,4),scale)
}
function hand(x,y,age,side=1) {
  if (age < -.55 || age > .57) return
  const approach=ease((age+.55)/.55), away=ease((age-.09)/.48)
  const lift=1-approach+away
  if (age>=0) {
    alpha(1-age/.53,()=>disc(x,y,11+age*95,null,white,3))
    alpha(1-age/.3,()=>disc(x,y,13+age*21,'#ffffff80'))
  }
  alpha(1-lift,()=>group(x+side*(20+lift*26),y+8+lift*27,()=>{
    c.scale(side,1)
    c.shadowColor='#00151f99'; c.shadowBlur=12; c.shadowOffsetY=5
    draw('M-5 34 L-14 23 Q-17 17 -11 16 L-6 18 L-6 1 Q-5 -7 1 -5 Q5 -4 5 1 L5 12 Q8 7 13 12 Q18 10 21 15 Q27 14 28 20 L28 27 Q28 32 21 41 L3 41 Z',white,ink,2.6)
    c.shadowBlur=0; c.shadowOffsetY=0
    line(5,12,5,17,ink,2); line(13,12,13,17,ink,2); line(21,15,21,19,ink,2)
    box(1,39,23,7,3,mint,ink,2)
  },1.02+.17*lift-.11*Math.exp(-age*age/.008),-.38*side))
}
function backdrop(t,pan) {
  box(0,0,720,360,0,gradient(0,0,0,360,ink,'#123a4b','#102d3e',ink))
  glow(352+pan,177,257,'#28d6c636')
  for(let i=-6;i<=6;i++) {
    const x=360+i*75+pan
    line(x,60,x,221,'#7ee4ea0e')
    line(x,221,360+i*201+pan,320,'#66edff21')
    if(i%2===0) {
      box(x-22,109,44,112,6,'#051d2c55')
      box(x-17,118,4,80,2,'#35a8b334')
      box(x+13,118,4,80,2,'#35a8b334')
    }
  }
  line(0,221,720,221,'#6ec4ca38')
  for(const y of [226,235,249,272,304]) line(0,y,720,y,'#87feec19')
  for(let i=0;i<44;i++) {
    const x=(i*131+pan+720)%720, y=90+(i*79+184-7*t)%184
    disc(x,y,i%3===0?1.35:.7,'#92e9ff44')
  }
  box(0,0,720,95,0,gradient(0,0,0,95,ink,'#06161eee','#06161e00'))
  box(0,268,720,92,0,gradient(0,268,0,326,'#06161e00',ink))
}
const cuts=[0,2.94,6.8,12.6,seconds]
function caption(t,title,accent=white) {
  const n = cuts.findIndex(s=>s>t)-1
  text('POPBACK',43,40,14,mint,'Arial',900,'left')
  text('0'+(n+1)+' / 04',677,40,14,dim,'Arial',700,'right')
  text(title,360,44,28,accent)
  for(let i=0;i<4;i++){
    const x=240+i*62
    box(x,326,54,5,3,'#24424e')
    if(t>=cuts[i]) box(x,326,Math.max(5,54*clamp((t-cuts[i])/(cuts[i+1]-cuts[i]))),5,3,mint)
  }
}
function qr(size) {
  const k=size/17
  box(-size/2-6,-size/2-6,size+12,size+12,6,white)
  // Deliberately decorative marks, never a real key or URL.
  group(-size/2,-size/2,()=>{
    for(let y=0;y<17;y++)for(let x=0;x<17;x++){
      if((x<6 && y<6)||(x>=11 && y<6)||(x<6 && y>=11)) continue
      if((x*x+3*x*y+5*y+7*x)%11<5) box(x*k,y*k,k+.2,k+.2,.3,ink)
    }
    for(const [x,y] of [[0,0],[12,0],[0,12]]){
      box(x*k,y*k,k*5,k*5,1,ink)
      box(x*k+k,y*k+k,k*3,k*3,1,white)
      box(x*k+2*k,y*k+2*k,k,k,.4,ink)
    }
  })
}
function wifi(t) {
  glow(360,143,60,'#53ffe532')
  disc(360,154,4.5,mint)
  for(let i=0;i<3;i++) alpha(.52+.48*Math.sin(t*5-i),()=>{
    arc(360,156,13+i*9,Math.PI*1.26,Math.PI*1.74,mint,4.2)
  })
}
function phone(x,host,t) {
  const col=host?mint:cyan
  const ready=t>=2.94, confirmed=t>=3.84
  group(x,175,()=>{
    oval(0,80,106,10,'#000c1750')
    box(-119,-67,238,137,22,'#020c12','#050c16',2)
    box(-119,-70,238,135,22,gradient(0,-70,0,65,'#518291','#233e4f','#415b6e'),col,1.2)
    box(-116,-67,232,129,20,'#020b13')
    box(-110,-61,220,117,15,gradient(-110,-60,110,50,'#123a49','#092431'))
    box(-107,-16,7,27,4,ink)
    disc(-103,-10,2,'#285373')
    if(confirmed) {
      glow(0,-4,75,'#62ffdf50')
      disc(0,-4,31,mint); check(0,-4,ink,1.5)
    } else if(ready || t < (host ? .88 : 1.49)){
      const title=ready?'พร้อม':host?'สร้างห้อง':'สแกนเข้าห้อง'
      const at=ready ? 3.72 : host ? .76 : 1.37
      group(0,1,()=>{
        box(-79,-23,158,42,13,ready?mint:host?mint:white)
        text(title,0,5,18,ink)
      },1-.06*Math.exp(-((t-at)**2)/.009))
      hand(16,2,t-at)
    } else if(host) group(0,-3,()=>qr(79),.7+.3*ease((t-.88)/.2))
    else {
      const u=ease((t-1.5)/.57)
      alpha(u,()=>group(-23*(1-u),-3,()=>qr(60),.45+.55*u))
      group(0,-3,()=>{
        for(let i=0;i<4;i++){
          draw('M-44 -27 L-44 -40 Q-44 -44 -40 -44 L-27 -44',null,mint,3)
          c.rotate(Math.PI/2)
        }
      })
      const y=-42+78*clamp((t-1.7)/.82)
      if(t<2.56) line(-42,y,42,y,'#00cbbb',3)
      if(t>2.53) group(0,-3,()=>{disc(0,0,27,mint);check(0,0,ink,1.5)},ease((t-2.53)/.16))
    }
    text(host?'เจ้าห้อง':'เครื่องเพื่อน',0,108,19,host?mint:white)
  },1,0)
}
function link(t) {
  backdrop(t,0); wifi(t)
  for(let i=0;i<7;i++) {
    const x=315+i*15
    disc(x,193,2+1.1*Math.sin(i-t*8),t>2.53?mint:'#6dbec4')
  }
  phone(181,true,t); phone(539,false,t)
  caption(t,t<1.27?'ใช้ Wi-Fi เดียวกัน':t<2.94?'สแกน QR จากเจ้าห้อง':'กดพร้อมทุกคน • รอ 5 วินาที')
}

// A player holding a phone with both hands. Legs plant at the floor while
// the chest, shoulders, head, hands and phone respond separately to motion.
function friend(x,t,hit,shoot,locked) {
  const pulse=hit<0?0:Math.sin(Math.min(1,hit/.45)*Math.PI)*Math.exp(-hit*3)
  const dy=Math.sin(3.2*t)*1.4
  const lean=Math.sin(t*2.4)*2+10*pulse
  group(x,180,()=>{
    oval(2,110,84,10,'#03131caa')
    for(const side of [-1,1]) {
      group(0,0,()=>{
        c.scale(side,1)
        draw('M1 17 L27 17 L31 46 L42 101 L21 102 L10 63 L-1 40 Z',gradient(5,44,35,53,'#152a42','#32465a','#162c42'),ink,2)
        draw('M24 41 L29 46 L35 71 L31 70 Z','#ff9455')
        draw('M19 97 L41 96 Q43 102 54 104 Q59 107 56 111 L18 111 Z','#e2e9ec',ink,2)
        line(23,105,36,104,'#314356',4)
      })
    }
    group(lean,dy,()=>{
      const edge = gradient(-47,0,46,0,'#a24026','#f47a32','#ffad56','#e4532b')
      draw('M-21 -51 L-40 -43 Q-49 -42 -47 -18 L-33 9 L-32 27 Q1 33 32 27 L34 11 L47 -21 Q49 -39 36 -44 L19 -51 Z',edge,'#361e21',2)
      draw('M-28 -31 L-26 20 L-12 27 L-23 25 Z M26 -30 L23 23 L8 28 L28 25 Z','#c44b26')
      draw('M-34 -42 Q-23 -56 -15 -55 L15 -55 Q22 -55 34 -42 L17 -27 L-16 -27 Z','#a23824')
      box(-12,-62,24,24,7,'#b65f40')
      group(lean*.22,-76+dy*.3,()=>{
        for(const s of [-1,1]) disc(s*22,1,5,'#da8260')
        draw('M-22 -12 Q-21 -28 -3 -25 Q17 -28 22 -13 L20 6 Q19 22 1 25 Q-19 23 -20 5 Z',
             gradient(-21,0,19,0,'#db835c','#ffbf86','#f5996e'),ink,1.8)
        draw('M-21 0 Q-31 -15 -22 -24 Q-21 -30 -12 -28 Q-8 -37 4 -31 Q12 -34 18 -26 Q30 -26 24 -5 L21 -1 L16 -13 Q2 -9 -10 -16 L-18 -9 Z',
             '#162237','#07172a',2)
        draw('M-16 -22 Q-7 -30 4 -25 M9 -26 L16 -22',null,'#354863',3)
        for(const s of [-1,1]) {
          if (pulse>.28 || t%3.71<.09) line(s*11,1,s*6,1,ink,2)
          else oval(s*9,1,2.1,3.1,ink)
          line(s*13,-6,s*7,-5,'#512b2a',1.8)
        }
        draw('M-5 11 Q0 15 5 11',null,'#713834',2)
      },1,-.08*lean/5)
      if (locked) {
        glow(0,1,59,'#62ffdf55')
        draw('M-29 -18 Q0 -24 29 -18 L25 23 Q0 29 -25 23 Z','#62ffdf2a',mint,1.5)
      }
      const lift=-37+Math.sin(t*3)*1.4-5*shoot
      for(const s of [-1,1]) {
        group(0,0,()=>{
          c.scale(s,1)
          draw('M37 -41 Q51 -40 53 -22 L54 -13 L34 -10 L31 -31 Z',edge,'#64291b',1.7)
          draw('M35 -13 L55 -16 L55 -8 L35 -5 Z','#ffd297')
          line(45,-4,24,lift+3,'#70362c',17)
          line(45,-4,24,lift+3,'#f5a36c',14)
          line(44,-5,26,lift+3,'#ffbf8a',6)
        })
      }
      group(0,lift,()=>{
        box(-29,-13,58,28,5,'#122437','#7da1b4',1.8)
        disc(15,-3,5,'#426580'); disc(15,-3,3,ink)
        disc(15,-3,1.4,cyan)
        for(const s of [-1,1]) box(s*27-6,-5,12,16,5,'#ffba84','#a95132',1.5)
        if(shoot>.01) {
          glow(15,-3,shoot*65,'#ff793bfe'); disc(15,-3,9*shoot,white)
        }
      })
    },1-.1*pulse,.06*pulse)
    if(hit>=0 && hit<.58) burst(0,0,hit,mint)
  })
}
function burst(x,y,t,col) {
  const u=clamp(t/.55)
  alpha(1-u,()=>{
    glow(x,y,72,col+'89')
    disc(x,y,17+u*54,null,col,3*(1-u))
    group(x,y,()=>{
      for(let i=0;i<13;i++){
        c.rotate(tau/13)
        const d=i%2===0?67:99
        line(21+d*u,0,29+d*u+15*(1-u),0,i%3?col:white,3*(1-u))
      }
    })
  })
}
function gun(kick,reload,shots,hip=false) {
  const n=hip ? 82 : reload>=0 && reload<.9 ? 54+Math.floor(30*reload) :
    !shots ? 83 : reload>=.9 ? 81 : (shots-1)*9+(kick>=0 && kick<.27 ? Math.min(8,1+Math.floor(30*kick)):0)
  group(360-224*.74,180-112*.74,()=>{
    c.drawImage(sheet,n%6*672+1,Math.floor(n/6)*336+1,670,334,1,1,670,334)
  },.74)
}
function lowerPhone(t) {
  const down=ease((t-14.32)/.65)-ease((t-15.5)/.48)
  const menu=ease((t-15.35)/.14)-ease((t-15.66)/.2)
  backdrop(t,0)
  group(360,188,()=>{
    const h=78-68*down
    box(-150,-h,300,2*h+7,14,ink,dim,2)
    box(-143,-h+4,286,2*h-4,12,gradient(0,-h,0,h,'#277a87','#0b2632'))
    if (down<.6) {
      alpha(1-down/.6,()=>{
        group(0,1,()=>{
          disc(0,0,20,ink,white,2)
          disc(0,0,2,mint)
          box(-24,20,48,55,4,ink)
          text('17',0,56,24,'#47ff91','Arial')
        })
      })
    }
    if (menu>0) alpha(menu,()=>{
      box(-78,-28,156,56,12,ink,mint,1.5)
      text('พักเกม',0,9,24,mint)
    })
  })
  const up=t>=15.5
  for(const s of [-1,1]) group(360+s*189,(up?183:145)+down*39,()=>{
    line(0,-15,0,40,mint,4)
    line(-10,30,0,40,mint,4); line(10,30,0,40,mint,4)
  },1,up?Math.PI:0)
  caption(t,up?'ยกเครื่องขึ้น เล่นต่อทันที':'ก้มเครื่องค้างครึ่งวินาทีเพื่อพัก')
}
function trigger(label,col,age,active,t) {
  const drag=ease((t-7.06)/.54)
  const x=lerp(634,600,drag),y=lerp(259,225,drag)
  if(t<7.65) {
    line(634,259,600,225,mint,3)
    disc(600,225,47,null,mint,1)
  }
  if(active) glow(x,y,93,col+'55')
  group(x,y,()=>{
    disc(0,0,47,active?col:'#071920ed',col,3)
    if(active) disc(0,0,53,null,col+'99',1.7)
    text(label,0,10,26,active?ink:col)
  },1-.07*Math.exp(-age*age/.008))
  hand(x-2,y+9,t<7.88 ? Math.max(-.38,Math.min(0,t-7.06))+Math.max(0,t-7.6) : age)
}
function reloadButton(age,focus) {
  const x=163,y=231,busy=age>=0 && age<.90
  disc(86,y,38,'#071920ea',white,1.5)
  text('เล็ง',86,y+6,20,white)
  group(x,y,()=>{
    if(focus) glow(0,0,80,'#62ffdf63')
    disc(0,0,38,'#071920ea',focus?mint:'#54808a',focus?3:1.7)
    const col=focus?mint:white
    if(busy) arc(0,0,30,-Math.PI/2,-Math.PI/2+tau*age/.9,mint,4)
    else {
      arc(0,0,15,-1.04,3.98,col,3.5)
      draw('M-16 -6 L-10 -17 L-3 -6 Z',col)
    }
  },.69)
}
function beam(x,y,ex,ey,t,col) {
  if(t<0||t>.32)return
  const u=clamp(t/.17),v=clamp((t-.10)/.22)
  const a=lerp(x,ex,v),b=lerp(y,ey,v),d=lerp(x,ex,u),e=lerp(y,ey,u)
  c.save(); c.shadowColor=col; c.shadowBlur=12
  line(a,b,d,e,col,8); line(a,b,d,e,white,3); glow(d,e,39,col+'dd'); c.restore()
}
function readyTeams(t) {
  backdrop(t,0)
  for (const [i,col] of ['#ff685c','#5caaff','#fed954','#64ed96'].entries()) {
    const x=150+i*140, side=i%2?'B':'A'
    group(x,165,()=>{
      disc(0,-38,20,col)
      draw('M-37 1 L-16 -12 Q0 5 16 -12 L37 1 L53 24 L31 36 L27 26 V67 H-27 V26 L-31 36 L-53 24 Z',col)
      text(side,0,41,27,ink,'Arial',900)
      if(t>3.3+i*.24) group(0,98,()=>check(0,0,mint,1.25),ease((t-3.3-i*.24)/.18))
    },ease((t-2.94-i*.09)/.27))
  }
  caption(t,'โหมดทีม • ใส่เสื้อตามสีในห้อง')
}

function demo(t) {
  const times=[8.2,9.1,10.5,12.15,12.38,12.61]
  const impacts=[25,15,50,0,0,0]
  const shots=times.filter(stamp=>stamp<=t).length
  const shot=t-(times[shots-1]??times[0]), hit=shot-.14
  const reload=t-times[5]
  const pan=-128*(1-ease((t-6.85)/.98))-45*ease((t-8.58)/.4)-110*ease((t-11.03)/.6)
          +45*ease((t-9.55)/.55)+110*ease((t-13.45)/.72)
  const lift=76*(ease((t-9.6)/.6)-ease((t-11)/.55))
  const incoming=t-9.08, locked=Math.abs(pan)<54
  backdrop(t,pan*.6)
  group(0,lift,()=>friend(360+pan,t,-1,Math.exp(-incoming*incoming/.02),false))
  gun(shot,reload,shots,t<7.36)
  if (locked && shots>0 && hit>=0 && hit<.52 && impacts[shots-1]) {
    burst(360,180,hit,mint)
    group(412,147-74*hit,()=>{
      c.shadowColor=ink; c.shadowBlur=5; c.shadowOffsetY=2
      text('−'+impacts[shots-1],0,0,34,white,'Arial',900)
    },1+.2*clamp(1-hit*5))
  }
  if(incoming>.13 && incoming<.8) {
    alpha(1-(incoming-.13)/.67,()=>{
      const red=c.createRadialGradient(360,166,68,360,166,307)
      red.addColorStop(0,'#ff00220a'); red.addColorStop(1,'#ff0022dd')
      box(0,0,720,360,0,red)
    })
  }
  disc(682,81,18,'#06161e99',white,1.2)
  draw('M675 72 H689 V77 L685 82 V91 H679 V82 L675 77 Z',white)
  line(676,76,688,76,ink,1.5)
  box(0,312,720,18,0,gradient(0,312,0,326,'#06161e00',ink))
  box(0,325,720,35,0,ink)
  const accent=locked?mint:white
  for(const stamp of times) beam(413,166,360,180,t-stamp,mint)
  beam(330,139,360,180,incoming,orange)
  const closest=times.reduce((a,b)=>Math.abs(t-a)<Math.abs(t-b)?a:b)
  const busy=reload>=0&&reload<.9
  trigger(busy?'…':'ยิง',busy?dim:accent,t-closest,!busy && t>7.6 && t<12.61,t)
  reloadButton(reload,t>=12.4&&reload<1.2)
  const title=t<7.95?'กดค้างแล้วลากเพื่อย้ายปุ่ม':t<9.02?'เล็งผ่านศูนย์ปืน • แตะยิง':t<9.95?'ดูสีกระสุนที่ท้ายปืน':t<11.55?'โดนหัว ลด 50':t<12.61?'แตะถี่ ยิงถี่':reload<1.35?'แตะ ↻ เพื่อเติมกระสุน':'พร้อมลุย!'
  caption(t,title,busy?mint:white)
}
function render(t) {
  c.setTransform(2,0,0,2,0,0)
  c.lineJoin='round'; c.lineCap='round'
  if (t<2.94) link(t)
  else if(t<5.45) readyTeams(t)
  else if(t<6.8) link(t-2.5)
  else if(t<14.18) demo(t)
  else lowerPhone(t)
}
if (process.argv[2]) {
  for (const time of process.argv.slice(2)) {
    render(Number(time))
    writeFileSync(process.env.W+'/frame-'+time+'.png',surface.toBuffer('image/png'))
  }
} else {
  const ff=spawn('ffmpeg',['-loglevel','error','-y','-f','rawvideo','-pixel_format','rgba',
    '-video_size','1440x720','-framerate',String(fps),'-i','pipe:0','-an','-c:v','libx264',
    '-preset','medium','-crf','16','-pix_fmt','yuv420p','-movflags','+faststart','-g','30',out],
    {stdio:['pipe','inherit','inherit']})
  const finished=once(ff,'close')
  for(let i=0;i<fps*seconds;i++){
    render(i/fps)
    if(!ff.stdin.write(surface.data()))await once(ff.stdin,'drain')
  }
  ff.stdin.end()
  const [code]=await finished
  if (code!==0) process.exitCode=1
}
