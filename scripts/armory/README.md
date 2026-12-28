# Popback Armory 0.6.8

[ดาวน์โหลดชุดโมเดล](https://github.com/st651102064101-design/Games/releases/download/popback-v0.6.8/Popback-Armory-0.6.8.zip) · [ชมคลิปพร้อมเสียง](https://github.com/st651102064101-design/Games/releases/download/popback-v0.6.8/Popback-Armory-0.6.8.mp4) · [ดูภาพตัวอย่าง](https://github.com/st651102064101-design/Games/releases/download/popback-v0.6.8/Armory-Studio.jpg)

ในเกม แตะ **เล่นคนเดียว → รูปปืน** หรือแตะรูปอาวุธในห้องก่อนกดพร้อม เลือกหมวด แตะภาพ กด **ฟังเสียง** แล้วเลือก **ใช้อาวุธนี้** แตะยิงหนึ่งนัด กดนิ่งเพื่อยิงต่อเนื่อง ปล่อยหรือลากเพื่อหยุด เมื่อเติมกระสุนเสร็จให้กดใหม่ ของขว้างใช้การแตะทีละลูก

### M134 MINIGUN

เปิด **เล่นคนเดียว → รูปปืน → ปืนกลหนัก → M134 MINIGUN → ลองยิง** หรือเลือกจากคลังในห้องก่อนกดพร้อม กด **ฟังเสียง** เพื่อฟังตัวอย่าง ในสนามลองยิง แตะ **ดูปืน** เพื่อหมุนดูทั้งกระบอก หรือแตะ **เดิน → วิ่ง → หยุดวิ่ง** เพื่อเปลี่ยนท่า กด **×** แล้วเลือก **ใช้อาวุธนี้** เพื่อใช้ในเกม

แตะยิงหนึ่งนัดหรือกดนิ่งเพื่อยิงต่อเนื่อง ลำกล้องจะหมุนพร้อมเสียงเริ่มหมุน ยิงรัว และผ่อนรอบเมื่อปล่อย ตัวเลขบนปืนเปลี่ยนสีตามจำนวนที่เหลือ ค่าที่ตั้งไว้ในเกมคือ 99 นัด ดาเมจพื้นฐาน 19 เว้น 55 มิลลิวินาทีต่อนัดช่วงยิงรัว เมื่อกระสุนหมดให้รอเปลี่ยนสายกระสุน 3.9 วินาทีแล้วกดยิงใหม่

[ดูคลิป M134 พร้อมเสียง](https://github.com/st651102064101-design/Games/releases/download/popback-v0.6.8/Popback-M134-0.6.8.mp4)

### ลองอาวุธโดยไม่เปิดกล้อง

แตะ **เล่นคนเดียว → รูปปืน → เลือกอาวุธ → ลองยิง** หรือเข้าจากคลังอาวุธในห้องก่อนกดพร้อม เล็งที่เป้าจำลอง แตะยิงทีละนัดหรือกดนิ่งเพื่อยิงต่อเนื่อง ลากปุ่มเพื่อย้ายตำแหน่ง ลองเดินหรือรีโหลดได้ ของขว้างให้แตะทีละลูก กระสุนหมดจะเติมเอง เมื่อเติมเสร็จให้กดอีกครั้ง

กด **×** เพื่อกลับไปเลือกปืน รุ่นที่ใช้ในเกมจะเปลี่ยนเมื่อแตะ **ใช้อาวุธนี้** เท่านั้น สนามลองยิงใช้กระสุนแยกจากแมตช์ รอยบนเป้าเป็นเอฟเฟกต์จำลองสำหรับลองดูจังหวะ ไม่ใช้วัดความแม่นยำของกล้องหรือส่งดาเมจให้ผู้เล่นอื่น

## เปิดดูโมเดล

แตก ZIP แล้วเปิดไฟล์ GLB ในโปรแกรมที่อ่าน glTF 2.0 ได้ เช่น Blender เลือก **File → Import → glTF 2.0** หากต้องการดูมือและการเคลื่อนปืน ให้ลอง `First-person/03-M16.glb` ใช้กล้องในไฟล์แล้วเลือกแอนิเมชันทีละคลิป หากต้องการหมุนดูอาวุธทั้งชิ้น ให้เปิดชื่อเดียวกันใน `Models`

| โฟลเดอร์ | เนื้อหา |
|---|---|
| Models | อาวุธเต็มชิ้น 40 รายการ แบ่งเป็น 8 หมวด |
| First-person | 40 มุมมองพร้อมท่าจับและกล้อง ชิ้นส่วนท้ายปืนบางส่วนย่อหรือตัดเพื่อให้เห็นศูนย์ชัด |
| Previews | ภาพพื้นโปร่งใส 760 × 328 จำนวน 40 ภาพที่ใช้ในเมนู |
| Props | 13 ชิ้น เช่น ลังกระสุน กล่องลูกซอง แม็กกาซีน สายกระสุน กล้องเล็ง และอุปกรณ์ทีมสำหรับจัดฉาก |
| Effects | แสงปากกระบอก 3 แบบ ปลอก 3 แบบ และแนวกระสุน รวม 7 โมเดลแยก |
| Sounds | เสียงยิงหรือขว้าง 80 ไฟล์ สลับกัน 2 เสียงต่อรุ่น เสียงเติมกระสุน 13 แบบ และเสียงโดรน 5 ไฟล์ |
| range.jpg | ฉากเป้าจำลองในสนามลองยิง เรนเดอร์จาก Blender โดยวางจุดกึ่งกลางไว้ที่ศูนย์ปืน |
| weapons.csv | รหัสอาวุธ ชื่อ หมวด ความจุ ดาเมจ ระยะเวลาต่อนัด และรหัสเสียงในเกม |

ภาพ Showcase.jpg จัดแสงและเรนเดอร์ใน Blender วิดีโอแสดง 8 ตัวอย่างจากตัวแสดงภาพของเกมโดยใช้ฉากกลาง แสงและฉากหลังในแอปขึ้นกับกล้องมือถือ ตัวเลขบนปืนในไฟล์ GLB เป็นเลขตอนกระสุนเต็ม ในแอปตัวเลข สี แสงปืน ปลอกกระสุนและวิถีกระสุนเปลี่ยนตามการเล่น อุปกรณ์จัดฉากใน Props ไม่มีปุ่มใช้งานในเกม

## Animation and audio

Each GLB is self-contained. Coordinates use +Y up and −Z forward in viewmodel units. The first-person camera is named Player, with a 52° vertical field of view and a 16∶9 aspect ratio. Models and First-person share a numeric prefix and metadata in `asset.extras`. These are glTF files for import, with no Unreal Engine project or Fab package included.

- P17 and P12 use skeletal animation with Idle, Draw, StartWalk, Walk, StopWalk, Fire, Reload, Holster and Aim.
- `Models/33-M134-MINIGUN.glb` has Idle, Fire_Start, Fire_Loop and Fire_Stop with a separate barrel assembly. `First-person/33-M134-MINIGUN.glb` has 60 joints and 11 clips: Idle, Equip, Walk, Sprint, Fire_Start, Fire_Loop, Fire_Stop, Reload, Inspect, Unequip and Aim.
- Other firearms have separate moving parts with Idle, Draw, Walk, Fire, Reload and Aim. Throws replace the final three with Throw, Replenish and Ready.
- The two presentations together have 495 animation clips. The 13 props and seven effects are static geometry. In the app the effect system places and moves the shot effects during play.
- Each report uses `Sounds/<report>0.wav` and `Sounds/<report>1.wav`. Reloads use `Sounds/load_<handling>.wav`. For throwables the pin and delayed explosion are part of the same cue. WAV files are mono PCM16 at 44.1 kHz.
- Practice uses the [DJI Mini 3 recording by DrinkingPeter](https://freesound.org/people/DrinkingPeter/sounds/706891/) (CC0). Rebuild `liftoff.wav`, `spindown.wav` and three independent rotor loops with `python3 scripts/armory/drone_sound.py /path/to/706891_14079947-hq.mp3`. Both clients mix these locally in camera space.
- The game intervals in weapons.csv are for play balance. A press held still starts repeating after 145 ms. A tap produces one shot. Dragging moves a control and cancels repeat. Release, pause, loss of input or a reload ends that press.

### Credits and reuse

Keep NOTICE.txt and SOUND_CREDITS.txt with redistributed assets and credit the relevant authors. P17 and P12 adapt [AnimatedPistol by JUST](https://sketchfab.com/3d-models/animatedpistol-d52bd01ee951440294a73c40c830a541) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changes include the rig conversion, camera, materials, timing, sights and round counter. The M134 adapts [Minigun-134 by spiritseth](https://sketchfab.com/3d-models/minigun-134-4644c2023d2f4fd1b4abeced5862326d) for the armory and [Minigun M-134 | First Person Animations by 1Matzh](https://sketchfab.com/3d-models/minigun-m-134-first-person-animations-be0238198a6742faaac6055dd24ef90e) for gameplay. Both are [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). We regrouped the meshes, baked the rig, adapted the timing, resized textures and added the display. See NOTICE.txt for details.

The game mixes [Minigun Burst Audio by rob762x51](https://pixabay.com/sound-effects/film-special-effects-minigun-burst-audio-34086/) into three cues for spin-up, sustained fire and braking. The downloadable armory ZIP contains only the two CC0 M134 single-shot edits for this weapon. The game cues stay in the app.

The 52 Freesound and six Wikimedia Commons sources include range recordings, blanks, handling foley and designed effects. Edits include trimming, EQ, mono mixing, layering and gain. See SOUND_CREDITS.txt for source links, creators, license versions and substitutions. The AUG uses M4A1 recordings, the M82 uses the related Barrett M107, and the MP5 uses blanks. Model labels describe the game inventory.

The edits famas0.wav and famas1.wav are adapted solely from [Famas rafale 3 coups by Trollmaster889](https://commons.wikimedia.org/wiki/File:Famas_rafale_3_coups.ogg). Both edits are released under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Each keeps only one report from a burst with a filtered and faded tail. These files can be obtained separately in the Sounds directory of the downloadable ZIP without installing the game.

## Rebuild from the Games repository

Run from the repository root with Python 3, NumPy, SciPy and Pillow. The prebuilt mobile data lives in `ios/Popback/Resources/Sidearm` and is packaged by both platforms. The rig, textures and grip data are already included. The app does not need Blender, a network download or these scripts to open the armory.

```sh
python3 scripts/armory/catalog.py --check
python3 scripts/armory/verify.py
python3 scripts/armory/export.py build/armory
npm install --prefix build/verify gltf-validator@2.0.0-dev.3.10
NODE_PATH="$PWD/build/verify/node_modules" node scripts/armory/check-glb.cjs build/armory
```

To compare packaged resources, pass one or more APKs, locally signed IPAs or Popback iOS source ZIPs as arguments to verify.py. The script checks the catalog files, index ranges, normals, motion lengths, audio onset and peak levels, credits and exact contents of the shipped Sidearm directory.

When changing the assets, keep existing network IDs stable. Run catalog.py without `--check` to update Swift, Java and the platform tables. The following commands rebuild the individual outputs. Run export.py again afterwards. Rendering uses Blender's Python module (tested with bpy 5.2.6). On supported Apple GPUs add `--gpu METAL`. Generating sounds requires the locally licensed source recordings listed in sources.tsv decoded to mono 44.1 kHz signed PCM16 and named by the first column of sources.tsv, for example `34982.wav`. The wm-prefixed entries use Wikimedia Commons page IDs. Use the original OGG for FAMAS and the original OGV for wm16858739. For the remaining Wikimedia entries decode the 240p VP9 transcode, taking just 130–160 seconds for wm57885404.wav.

```sh
python3 scripts/armory/minigun.py /path/to/minigun-134.glb /path/to/minigun_m-134__first_person_animations.glb
python3 scripts/armory/rotary_sound.py /path/to/freesound_community-minigun-burst-audio-34086.mp3
python3 scripts/armory/arsenal.py
python3 scripts/armory/motion.py
python3 scripts/armory/effects.py
python3 scripts/armory/studio.py --samples 36
python3 scripts/armory/sound.py /path/to/recordings
python3 scripts/armory/range.py ios/Popback/Resources/Sidearm/range.jpg
python3 scripts/armory/showcase.py build/armory/Showcase.jpg --minigun --width 2560 --samples 64
```

The preview reel uses macOS, SceneKit, Xcode, FFmpeg and the Python audio dependencies. Run `PYTHON=python3 scripts/armory/demo.sh build/armory.mp4` with the output directory already created.

To render the M134 walkthrough alone, run `PYTHON=python3 scripts/armory/demo.sh build/m134.mp4 --minigun`. The MP3 conversion uses FFmpeg. The three original M134 inputs are only needed to regenerate these assets.
