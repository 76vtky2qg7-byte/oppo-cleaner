import schema from '../payload/feedback.json' with {type:'json'}

const repo = '76vtky2qg7-byte/oppo-cleaner'
const labels = ['success','partial','failure','critical','unsupported','suggestion']
const sensitive = new RegExp(schema.private, 'iu')
const reply = (status, data = {}) => Response.json(data, {status, headers:{'Cache-Control':'no-store'}})
const exact = (v, fields) => v && typeof v === 'object' && !Array.isArray(v) &&
  Object.keys(v).sort().join(' ') === fields && Object.keys(v).every(k=>!k.includes(' '))
const matches = (v, re) => typeof v === 'string' && re.test(v) && !/\s/.test(v)
function valid(v) {
  return exact(v, 'android app coloros comment errors model region result stages windows') &&
    v.app === '1.6' && matches(v.model, /^(unknown|[A-Z]{2,5}\d{2,5}[A-Z]?)$/) &&
    matches(v.android,/^(unknown|\d{1,2})$/) && matches(v.coloros,/^(unknown|V?\d{1,2}(\.\d{1,3}){0,3})$/i) &&
    matches(v.region,/^(unknown|[A-Z]{2,6})$/) && matches(v.windows,/^(unknown|1[01]-\d{5})$/) &&
    schema.results.includes(v.result) && Array.isArray(v.stages) && new Set(v.stages).size === v.stages.length &&
    v.stages.every(s=>schema.stages.includes(s)) && Array.isArray(v.errors) && v.errors.length <= 20 &&
    v.errors.every(e=>exact(e,'count reason') && schema.reasons.includes(e.reason) && Number.isInteger(e.count) && e.count>0 && e.count<=9999) &&
    typeof v.comment === 'string' && v.comment.isWellFormed() && [...v.comment].length<=10000 && !sensitive.test(v.comment.normalize('NFKC'))
}
async function digest(s){
  const bytes = await crypto.subtle.digest('SHA-256',new TextEncoder().encode(s))
  return Array.from(new Uint8Array(bytes),n=>n.toString(16).padStart(2,'0')).join('')
}
async function read(request){
  const reader = request.body.getReader()
  const decoder = new TextDecoder('utf-8',{fatal:true})
  let size=0, text=''
  for (;;) {
    const {done,value} = await reader.read()
    if(done) break
    size+=value.length
    if(size>65536){await reader.cancel();return null}
    text+=decoder.decode(value,{stream:true})
  }
  return JSON.parse(text+decoder.decode())
}
function github(env,path,options={}){
  return fetch('https://api.github.com'+path,{
    ...options,redirect:'manual',signal:AbortSignal.timeout(12000),
    headers:{Authorization:'Bearer '+env.GITHUB_TOKEN,'User-Agent':'OPPO-Cleaner','Content-Type':'application/json',Accept:'application/vnd.github+json'}
  })
}
export default {
  async fetch(request,env){
    const path = new URL(request.url).pathname
    if(path==='/health' && request.method==='GET'){
      if(!env.GITHUB_TOKEN || !env.GATE)return reply(503)
      return env.GATE.get(env.GATE.idFromName('feedback')).fetch('https://internal/health')
    }
    if(path!=='/v1/feedback') return reply(404)
    if(request.method!=='POST') return reply(405)
    if(!/^application\/json(;|$)/i.test(request.headers.get('content-type')||'')) return reply(415)
    if(!env.GITHUB_TOKEN || !env.GATE) return reply(503)
    const ip=request.headers.get('CF-Connecting-IP')
    if(!ip) return reply(403)
    let v
    try {v=await read(request); if(!valid(v))return reply(400)} catch {return reply(400)}
    const client=await digest(env.GITHUB_TOKEN+'|'+ip)
    const key=await digest(JSON.stringify([client,v.windows,v.model,v.android,v.coloros,v.region,v.result,[...v.stages].sort(),v.comment.trim().replace(/\s+/g,' '),v.errors.map(e=>[e.reason,e.count]).sort()]))
    const gate=env.GATE.get(env.GATE.idFromName('feedback'))
    return gate.fetch('https://internal/submit',{method:'POST',body:JSON.stringify({v,client,key})})
  }
}
export class FeedbackGate {
  constructor(ctx,env){
    this.sql=ctx.storage.sql
    this.env=env
    this.sql.exec('CREATE TABLE IF NOT EXISTS requests (id TEXT PRIMARY KEY, client TEXT, created INTEGER, issue INTEGER)')
  }
  async fetch(request){
    if(request.method==='GET'){
      this.sql.exec('SELECT 1 FROM requests LIMIT 1').toArray()
      if(!this.health || Date.now()>=this.health.until){
        this.health={until:Date.now()+120000,result:github(this.env,'/user').then(r=>r.status===200,()=>false)}
      }
      const ready=await this.health.result
      return reply(ready ? 200 : 503,{ready})
    }
    const {v,client,key}=await request.json()
    const now=Date.now(), sql=this.sql
    sql.exec('DELETE FROM requests WHERE created < ?',now-86400000)
    const old=sql.exec('SELECT issue FROM requests WHERE id=?',key).toArray()[0]
    if(old)return old.issue ? reply(200,{issue:old.issue}) : reply(409)
    const [recent]=sql.exec('SELECT COUNT(*) AS total, SUM(client=?) AS personal FROM requests WHERE created>?',client,now-3600000).toArray()
    if(recent.personal>=5 || recent.total>=60)return reply(429)
    // Reserve before yielding. Keep uncertain POSTs for 24 hours to prevent duplicate issues.
    sql.exec('INSERT INTO requests VALUES (?,?,?,NULL)',key,client,now)
    const tag=labels[schema.results.indexOf(v.result)]
    const tags=['feedback',tag]
    if(['partial','failure','critical','unsupported'].includes(tag) || v.model==='unknown' || v.stages.includes(schema.stages[2]))tags.push('compatibility-review')
    const body=[
      'OPPO Cleaner '+v.app+' · Windows '+v.windows,
      'Модель '+v.model+' · Android '+v.android+' · ColorOS '+v.coloros+' · Регион '+v.region,
      'Этапы — '+(v.stages.join(', ')||'не выбраны'),
      ...v.errors.map(e=>e.reason+' × '+e.count),'',
      ...v.comment.split(/\r\n|[\r\n\u2028\u2029]/u).map(line=>'    '+line)
    ].join('\n')
    try{
      const r=await github(this.env,'/repos/'+repo+'/issues',{
        method:'POST',
        body:JSON.stringify({title:'[Отзыв] '+v.model+' · '+v.result,body,labels:tags})
      })
      if(r.status!==201)return reply(502)
      const {number}=await r.json()
      if(!Number.isSafeInteger(number) || number<=0)return reply(502)
      sql.exec('UPDATE requests SET issue=? WHERE id=?',number,key)
      return reply(201,{issue:number})
    }catch{return reply(502)}
  }
}
