const fs = require('node:fs');
const assert = require('node:assert/strict');
const {select} = require('../diakitw-desktop/app/updates.cjs');
const feed = fs.readFileSync(process.argv[2] || 'updates/v1.json', 'utf8');
const manifest = JSON.parse(fs.readFileSync('manifest.json', 'utf8'));
const byId = Object.fromEntries(manifest.platforms.map(p => [p.id, p]));
const cur = byId['mac-silicon'];
const CV = cur.version;
const CB = cur.build;
const channel = manifest.prerelease ? 'preview' : 'stable';
const other = channel === 'stable' ? 'preview' : 'stable';
for (const [platform, id] of Object.entries({'macos-arm64':'mac-silicon','macos-x86_64':'mac-intel','windows-x64':'windows','linux-x64':'linux'})) {
  const p = byId[id];
  const preview = select(feed, platform, channel, '0.5.5', 55);
  assert.equal(preview?.version, CV);
  assert.equal(preview?.build, CB);
  // В релизе лежит ровно тот файл, на который указывает манифест: имя с
  // «unsigned» — это и есть имя ассета, подписанных DMG у линии нет.
  const expectedURL = p.url;
  assert.equal(preview?.asset.url, expectedURL);
  assert.equal(preview?.asset.size, p.size_bytes);
  assert.equal(preview?.asset.sha256, p.sha256);
  assert.equal(select(feed, platform, channel, '1.0.2', 102)?.version, CV);
  assert.equal(select(feed, platform, channel, CV, CB), null);
  // Канал stable в линии 1.1.x не публикуется: прежние записи 0.5.x сняты,
  // поэтому stable-клиент не получает предложения.
  assert.equal(select(feed, platform, other, '0.5.4', 54), null);
  assert.equal(select(feed, platform, other, CV, CB), null);
}
assert.equal(select(feed, 'android', 'preview', '0.5.5', 55), null);
assert.equal(select(feed, 'android', 'stable', '0.5.5', 55), null);
assert.equal(select(feed, 'android', 'stable', '0.5.4', 54), null);
console.log(`PASS: v1 ${channel} ${CV}/${CB} desktop only; other channel and legacy Android remain isolated`);
