// Run with NODE_PATH pointing to a local install of Khronos gltf-validator.
const validator = require("gltf-validator")
const fs = require("node:fs")
const path = require("node:path")
const assert = require("node:assert/strict")
const folder = process.argv[2]
const counts = {"Models":40,"First-person":40,"Props":13,"Effects":7}
const paired = new Map()
function checkInventory(bytes, section, file) {
  const gltf = JSON.parse(bytes.toString("utf8",20,20+bytes.readUInt32LE(12)))
  if (section === "Props" || section === "Effects") return
  const {id,category,capacity,intervalMS,report,reload} = gltf.asset.extras
  assert(Number.isInteger(id) && id >= 0 && id < counts.Models)
  assert(file.startsWith(String(id).padStart(2,"0")+"-"), file)
  assert(capacity > 0 && category >= 0 && category < 8 && (intervalMS === 0) === (category === 7))
  assert(fs.existsSync(path.join(folder,"Previews",file.replace(/\.glb$/, ".png"))), file)
  // Throws have the pin and the delayed blast in the same cue.
  assert.equal(category === 7, reload === "pin")
  const sounds = [report+"0",report+"1"]
  if (category !== 7) sounds.push("load_"+reload)
  for (const sample of sounds) {
    assert(fs.existsSync(path.join(folder,"Sounds",sample+".wav")), sample)
  }
  const expected = id < 2 ? "Idle Draw StartWalk Walk StopWalk Fire Reload Holster Aim"
    : id === 33 ? (section === "Models" ? "Idle Fire_Start Fire_Loop Fire_Stop"
      : "Idle Equip Walk Sprint Fire_Start Fire_Loop Fire_Stop Reload Inspect Unequip Aim")
    : category === 7 ? "Idle Draw Walk Throw Replenish Ready" : "Idle Draw Walk Fire Reload Aim"
  assert.deepEqual(gltf.animations.map(a=>a.name), expected.split(" "), file)
  if (id === 33) {
    const fps = section === "First-person"
    assert(gltf.asset.copyright.includes(fps ? "1Matzh" : "spiritseth"))
    assert(gltf.nodes.some(n=>n.name==="Barrels"))
    if (fps) {
      assert.equal(gltf.skins[0].joints.length,60)
      assert(gltf.nodes.some(n=>n.name==="Counter"))
    }
  }
  if (section === "First-person") {
    assert.equal(gltf.cameras.length,1)
    assert.equal(gltf.cameras[0].name,"Player")
    assert(gltf.nodes.some(n=>n.camera===0))
    assert.deepEqual(paired.get(id), {file,meta:gltf.asset.extras})
    paired.delete(id)
  } else {
    assert(!paired.has(id))
    paired.set(id,{file,meta:gltf.asset.extras})
  }
}
const totals = { files:0, errors:0, warnings:0, clips:0 }
const diagnostics = new Map()
;(async () => {
  for (const section of ["Models","First-person","Props","Effects"]) {
    const dir = path.join(folder,section)
    const files = fs.readdirSync(dir).filter(f=>f.endsWith(".glb")).sort()
    assert.equal(files.length,counts[section],section)
    for (const file of files) {
      const bytes = fs.readFileSync(path.join(dir,file))
      checkInventory(bytes, section, file)
      const report = await validator.validateBytes(new Uint8Array(bytes), {uri:file,maxIssues:15000})
      totals.files++
      totals.errors+=report.issues.numErrors
      totals.warnings+=report.issues.numWarnings
      totals.clips+=report.info?.animationCount ?? 0
      for (const item of report.issues.messages.filter(x=>x.severity<2)) {
        if (!diagnostics.has(item.code)) diagnostics.set(item.code,[section,file,item.message,item.pointer])
      }
    }
  }
  assert.equal(paired.size,0)
  assert.equal(totals.clips,495)
  console.log(totals)
  for (const [key,msg] of diagnostics) console.log(key, ...msg)
  if (totals.errors || totals.warnings) process.exitCode=1
})().catch(err=>{console.error(err);process.exitCode=1})
