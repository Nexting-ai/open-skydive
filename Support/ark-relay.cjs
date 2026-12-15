// Run in memory over a private SSH stdio channel. No listener or files on the server.
const https = require('node:https')
const rl = require('node:readline').createInterface({input: process.stdin})
const key = process.env[process.argv[1]]
const model = process.argv[2]
if (!key || !model) process.exit(3)
const send = (id, fields) => process.stdout.write(JSON.stringify({id,...fields})+'\n')
const active = new Map()
const agent = new https.Agent({keepAlive:true,maxSockets:2,timeout:30000})
// Optional split transport. The provider TLS session, certificate verification
// and authorization stay here. Only ciphertext passes to the client for delivery.
const streams = new Map()
const tls = require('node:tls')
const {Duplex} = require('node:stream')
const {randomUUID} = require('node:crypto')
const host = 'ark.cn-beijing.volces.com'
if (process.argv[3] === 'client-route') {
  agent.createConnection = () => {
    const id = randomUUID()
    const wire = new Duplex({
      read() {},
      write(data, _, cb) { send(id, {tls:data.toString('base64')}); cb() },
      destroy(_, cb) { streams.delete(id); send(id,{tlsEnd:true}); cb() }
    })
    streams.set(id,wire)
    return tls.connect({socket:wire,servername:host,host,rejectUnauthorized:true,
      minVersion:'TLSv1.2',ALPNProtocols:['http/1.1']})
  }
}
rl.on('line', line => {
  let msg
  try { msg = JSON.parse(line) } catch { return }
  const {id, body, cancel} = msg
  if (msg.tlsEnd) { streams.get(id)?.push(null); return }
  if (msg.tls) { streams.get(id)?.push(Buffer.from(msg.tls,'base64')); return }
  if (cancel) { active.get(id)?.destroy(); return }
  if (!body || body.model !== model || !body.stream || !Array.isArray(body.messages)
      || body.messages.length !== 2 || active.size > 1) return send(id,{end:true,status:400})
  const start = Date.now()
  send(id,{timing:"received",ms:0})
  const payload = JSON.stringify({
    model, messages:body.messages, stream:true, max_tokens:256, temperature:0,
    thinking:{type:'disabled'}, response_format:{type:'json_object'}
  })
  let finished = false
  function end(status) {
    if (finished) return
    finished = true
    active.delete(id)
    send(id,{end:true,status})
  }
  const req = https.request({host,path:'/api/v3/chat/completions',method:'POST',agent,
    headers:{'Authorization':'Bearer '+key,'Content-Type':'application/json',
      'Content-Length':Buffer.byteLength(payload),'Accept':'text/event-stream'}}, r => {
    if (r.statusCode !== 200 || !r.headers['content-type']?.includes('text/event-stream')) {
      r.resume()
      return end(r.statusCode >= 400 ? r.statusCode : 502)
    }
    send(id,{status:200})
    r.on('data', b => send(id,{chunk:b.toString('base64')}))
    r.on('end', () => end(200))
    r.on('error', () => end(502))
    r.on('aborted', () => end(502))
  })
  active.set(id, req)
  req.on('error', () => end(502))
  req.on('close', () => end(502))
  req.on('finish',()=>send(id,{timing:'uploaded',ms:Date.now()-start}))
  req.setTimeout(30000, () => req.destroy())
  req.end(payload)
})
rl.on('close', () => { for (const r of active.values()) r.destroy(); agent.destroy(); process.exit() })
send(0,{ready:true})
