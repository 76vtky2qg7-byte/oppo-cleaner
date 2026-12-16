import {test} from 'node:test'
import assert from 'node:assert/strict'
import {DatabaseSync} from 'node:sqlite'
import {readFileSync} from 'node:fs'
import {join} from 'node:path'
import worker,{FeedbackGate} from './index.mjs'
import schema from '../payload/feedback.json' with {type:'json'}
const sample={app:'1.6',model:'CPH2159',android:'13',coloros:'V13.0',region:'RU',windows:'11-22631',result:schema.results[4],stages:schema.stages.slice(0,2),comment:'Проверка\r\n#2',errors:[]}
function setup(t, status=201){
  const db=new DatabaseSync(':memory:')
  const calls=[]
  const env={GITHUB_TOKEN:'test-only'}
  const gate=new FeedbackGate({storage:{sql:{exec:(s,...a)=>{
    const rows=db.prepare(s).all(...a)
    return {toArray:()=>rows}
  }}}},env)
  env.GATE={idFromName:x=>x,get:()=>({fetch:(url,init)=>gate.fetch(new Request(url,init))})}
  t.mock.method(globalThis,'fetch',async(url,opts)=>{
    assert.equal(opts.redirect,'manual')
    if(url==='https://api.github.com/user'){
      calls.push('health')
      return Response.json({login:'private'},{status})
    }
    assert.equal(url,'https://api.github.com/repos/76vtky2qg7-byte/oppo-cleaner/issues')
    assert.equal(opts.headers.Authorization,'Bearer test-only')
    calls.push(JSON.parse(opts.body))
    return Response.json({number:calls.length},{status})
  })
  const send=(data,ip='192.0.2.1')=>worker.fetch(new Request('https://unit.test/v1/feedback',{method:'POST',headers:{'content-type':'application/json','cf-connecting-ip':ip},body:JSON.stringify(data)}),env)
  const health=()=>worker.fetch(new Request('https://unit.test/health'),env)
  return {calls,send,db,health}
}
test('public payload, scoped deduplication, simultaneous requests, expiration',async t=>{
  const {send,calls,db}=setup(t)
  const results=await Promise.all([send(sample),send(sample)])
  assert.equal(calls.length,1)
  assert.ok(results.some(r=>r.status===201))
  assert.ok(results.every(r=>[200,201,409].includes(r.status)))
  assert.deepEqual(await (await send(sample)).json(),{issue:1})
  assert.deepEqual(calls[0].labels,['feedback','unsupported','compatibility-review'])
  assert.ok(calls[0].body.includes('    Проверка\n    #2'))
  assert.doesNotMatch(JSON.stringify(calls),/192\.0|test-only/)
  assert.equal((await send(sample,'192.0.2.2')).status,201)
  db.exec('UPDATE requests SET created=0')
  assert.equal((await send(sample)).status,201)
})
test('reject unsafe, malformed, oversized and unrecognized input',async t=>{
  const {calls,send}=setup(t)
  for(const patch of [{extra:'id'},{model:'123456789'},{errors:[{reason:'offline',count:1,raw:'private'}]},{result:[]},{region:'A\n'},{stages:['invalid']},{comment:'x'.repeat(70000)},...['я'.repeat(10001),'@user','C:\\Users\\Bob','+٧ ١٢٣ ٤٥٦ ٧٨ ٩٠','password: example','https://test','123456789123456'].map(comment=>({comment}))]){
    assert.equal((await send({...sample,...patch})).status,400)
  }
  assert.equal(calls.length,0)
})
test('rate limit and global quota',async t=>{
  const {send,calls}=setup(t)
  for(let i=0;i<60;i++)assert.equal((await send({...sample,comment:String(i)},'net'+Math.floor(i/5))).status,201)
  assert.equal((await send(sample,'other')).status,429)
  assert.equal(calls.length,60)
})
test('per-client quota and ambiguous failures never retried',async t=>{
  const {send,calls}=setup(t,503)
  assert.equal((await send(sample)).status,502)
  assert.equal((await send(sample)).status,409)
  for(let i=0;i<4;i++)assert.equal((await send({...sample,comment:String(i)})).status,502)
  assert.equal((await send({...sample,comment:'new'})).status,429)
  assert.equal(calls.length,5)
})
test('10000 Unicode characters and optional error categories',async t=>{
  const {send,calls}=setup(t)
  const v=process.env.GITHUB_ACTIONS ? JSON.parse(readFileSync(join(process.env.RUNNER_TEMP,'client.json'),'utf8')) :
    {...sample,comment:'я'.repeat(9999)+'👍',errors:[{reason:'unauthorized',count:1}]}
  assert.equal([...v.comment].length,10000)
  assert.equal((await send(v)).status,201)
  assert.ok(calls[0].body.includes('unauthorized × 1'))
})

for(const status of [200,401,302]){
  test('readiness checks credentials and ignores redirects: '+status,async t=>{
    const {health,calls}=setup(t,status)
    const r=await health()
    assert.equal(r.status,status===200?200:503)
    assert.deepEqual(await r.json(),{ready:status===200})
    await health()
    assert.deepEqual(calls,['health'])
  })
}
