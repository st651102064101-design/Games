# Camera-free motion replay

Run from the repository root on macOS with Swift, FFmpeg, Python 3 and an Android SDK. The first command retrieves nine public photos. The optional Record3D file comes from [the original indoor RGB-D sequence](https://huggingface.co/datasets/jizhuochen/record3d-mapping-jump-20261021). Omit the last argument of sequence.py to run just the composites. Use a fresh output directory.

```sh
python3 tests/cover-fixtures/download.py /tmp/popback-cover-data
curl -fL https://huggingface.co/datasets/jizhuochen/record3d-mapping-jump-20261021/resolve/main/2026-10-21--16-22-34.r3d -o /tmp/room.r3d
python3 tests/cover-fixtures/motion/sequence.py /tmp/popback-cover-data /tmp/motion-data /tmp/room.r3d
ios/Popback/Tests/check-motion.sh /tmp/motion-data > /tmp/apple.log
ANDROID_SERIAL=emulator-5554 android/test/replay-motion.sh /tmp/motion-data > /tmp/android.log
python3 tests/cover-fixtures/motion/score.py /tmp/motion-data/labels.json /tmp/apple.log /tmp/android.log
```

Choose the appropriate test emulator serial. The Android runner installs debug and test APKs. The Apple command runs on Mac. For the recorded device runs a temporary iOS test build called MotionReplay.run with the same decoded frames and model. Production apps contain no test frames.

## What the scores measure

The target is on the optical axis at 2 m. Each model receives every decoded video frame sequentially at original ordering. Timing measures inference only, excluding decoding, scheduling and display. Tests check the central ray and reverse projectile crossing, not final rendered drone pixels or live frame rate.

Frames 0–39 and 40–79 use a translated hand and pillow cut from [the shared photos](../manifest.json) over a static room at 10 Hz. Alpha at the centre before encoding supplies the expected mask. Both move in and out twice. All three devices cleared the centre on the first uncovered frame for all four exits. Android also reported clear for one covered frame in the pillow sequence.

Frames 80–159 use Record3D frames 160–239, selected for a near/far transition and confidence independently of predictions. A 5×5 median of at least 13 valid medium/high confidence samples supplies centre depth. The cutoff is 1.96 m including the game's 4 cm bias. Reference −1 excludes missing or ambiguous samples within 5 cm of the cutoff. Three frames were excluded. The source does not establish the exact phone model. No live LiDAR readings were taken on the test iPhone. The AI saw RGB alone without tracked 3D calibration.

| Device | Hand | Pillow | Room near | Room clear |
|---|---:|---:|---:|---:|
| iPad Air 5 | 40/40 | 40/40 | 12/17 | 60/60 |
| iPhone 17 Pro Max, AI only | 40/40 | 40/40 | 12/17 | 60/60 |
| Android 15 arm64 emulator | 40/40 | 39/40 | 6/17 | 59/60 |

See [frame decisions](results.csv). These short clips do not validate sensor parity. The clear frames dominate the room clip, so evaluate near and clear separately.

## Priority 1 replay

Use a dedicated emulator with the Android fullscreen introduction already dismissed. Provide the two local test images (centered player and empty desk). Keep paths absolute. All installs are sequential so a reinstall cannot terminate an active test.

```sh
ANDROID_SERIAL=emulator-5554 bash tests/cover-fixtures/motion/priority1.sh /tmp/motion-data /tmp/popback-cover-data /tmp/person.jpg /tmp/desk.jpg
```

The runner returns nonzero for any scored motion error. The [new frame log](priority1.csv) contains 160 frames per platform. Both pipelines got 40/40 hand and 40/40 pillow composite frames correct. In the recorded room the Apple model on Mac got 12/17 near and 60/60 clear. Android on the emulator got 12/17 near and 59/60 clear. Both missed some transitions. The replay assumes a fixed camera pose for temporal filtering. These clips were used for tuning and are not independent validation.

The 80 practice rounds advance a simulated clock by an hour. This checks state transitions and automatic reload, without testing real-time heating, battery, or camera throughput. Four-seat testing runs local clients. The 100 reconnects use the Swift host on Mac and the Android client, with forced socket loss and a virtual match clock. The emulator connects directly to the host port.

## Near-surface regression and endurance

The [iPhone 17 Pro Max](near/phone.txt), [iPad Air 5](near/segment.txt) and [Android 15 arm64 emulator](near/hourAndroid.txt) each scored 17/17 near, 60/60 clear, 40/40 hand and 40/40 pillow. Three ambiguous depth frames remain excluded. These are tuning clips, with fixed camera transforms, replayed through local AI. They cannot establish general accuracy or live LiDAR equivalence.

The endurance workload renders the M134 while decoding and analyzing RGB fixtures. Each log includes per-frame classifications for the first pass, then periodic throughput and OS thermal states. It does not exercise live camera acquisition, matchmaking or network latency. Processing gaps measure entire replay steps including pacing. An interrupted iPad run reached serious heat before the rendering changes. The recorded post-change segment reached 2,452 seconds before interruption, so iPad endurance remains unverified. Only the final uninterrupted segments are included. The physical iPhone completed 3,600 seconds at peak fair. Android completed 3,600 seconds on an emulator, which cannot validate device temperatures.

Run Android with HEAT_SECONDS=3600 and ANDROID_SERIAL set for replay-motion.sh. Build an iOS probe with DEVELOPMENT_TEAM set using build-heat-replay.sh and the fixture directory plus a new output directory outside the source tree. The probe uses the app's bundle ID. Install the probe on a test device, launch, retrieve Documents/occlusion-test.log and reinstall the regular Release build. Keep this fixture build out of distribution.

The acceptance check requires 3,600 uninterrupted seconds, at least eight analyzed frames per second on average, no missing depth maps, no processing gap over three seconds, no serious heat, and progress reports at most 20 seconds apart. Temperatures are OS states, not degrees.

```sh
python3 tests/cover-fixtures/motion/check-heat.py tests/cover-fixtures/motion/near/{phone,hourAndroid}.txt
```
