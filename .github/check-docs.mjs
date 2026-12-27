import { readFileSync, statSync, readdirSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import assert from 'node:assert/strict'

const read = file => readFileSync(file, 'utf8')
const files = ['README.md', 'NOTICE', 'contracts/README.md',
  ...readdirSync('docs').filter(f => f.endsWith('.md')).map(f => 'docs/' + f)]
for (const file of files) {
  for (const [, link] of read(file).matchAll(/(?:\]\(|src="|href=")([^")\s]+)/g)) {
    if (/^(https?:|mailto:|#)/.test(link)) continue
    const target = resolve(dirname(file), link.split('#')[0])
    const stat = statSync(target)
    assert(stat.isDirectory() || stat.size > 0, file + ' links to empty file ' + link)
  }
}

const manifest = JSON.parse(read('web/public/posy.json'))
const roles = ['launcher', 'locker', 'works', 'book', 'feeder', 'one', 'master', 'door', 'platform']
const table = read('contracts/README.md').split('## Live deployment')[1].split('## ')[0]
const rows = [...table.matchAll(/\x60(0x[\da-fA-F]{40})\x60\]\(https:\/\/elysium\.kinetiq\.xyz\/address\/\1\)/g)]
assert.deepEqual(rows.map(row => row[1]), roles.map(role => manifest[role]))
console.log('Verified local links and deployment table')
