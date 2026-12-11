const fs = require('node:fs');
const assert = require('node:assert/strict');
const {select} = require('../diakitw-desktop/app/updates.cjs');
const feed = fs.readFileSync(process.argv[2] || 'updates/v1.json', 'utf8');
const manifest = JSON.parse(fs.readFileSync('manifest.json', 'utf8'));
const byId = Object.fromEntries(manifest.platforms.map(p => [p.id, p]));
const cur = byId['mac-silicon'];
const CV = cur.version;
const CB = cur.build;
// Канал берётся из самой ленты: обычный выпуск идёт в stable, предрелиз — в
// preview. Прежняя редакция требовала только preview и падала на релизе.
const current = JSON.parse(feed).releases.find(r => r.version === CV && r.build === CB);
assert.ok(current, 'в ленте есть запись текущей версии');
const channel = current.channel;
const other = channel === 'stable' ? 'preview' : 'stable';
for (const [platform, id] of Object.entries({'macos-arm64':'mac-silicon','macos-x86_64':'mac-intel','windows-x64':'windows','linux-x64':'linux'})) {
  const p = byId[id];
  const offered = select(feed, platform, channel, '0.5.5', 55);
  assert.equal(offered?.version, CV);
  assert.equal(offered?.build, CB);
  // В релизе лежит ровно тот файл, на который указывает манифест: имя с
  // «unsigned» — это и есть имя ассета, подписанных DMG у линии нет.
  assert.equal(offered?.asset.url, p.url);
  assert.equal(offered?.asset.size, p.size_bytes);
  assert.equal(offered?.asset.sha256, p.sha256);
  assert.equal(select(feed, platform, channel, '1.0.2', 102)?.version, CV);
  assert.equal(select(feed, platform, channel, CV, CB), null);
  // Запись живёт ровно в одном канале: в противоположном предложения нет.
  assert.equal(select(feed, platform, other, '0.5.5', 55), null);
  assert.equal(select(feed, platform, other, CV, CB), null);
}
assert.equal(select(feed, 'android', channel, '0.5.5', 55), null);
assert.equal(select(feed, 'android', channel, '0.5.4', 54), null);
console.log(`PASS: v1 ${CV}/${CB} channel=${channel} desktop only; Android remains in its own feed`);
